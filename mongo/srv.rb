# The two DNS lookups a mongodb+srv:// string needs: its servers, from SRV
# records, and its authSource and replicaSet, from a TXT record. Plain Ruby
# over UDPSocket, and TCP for a reply too big for UDP, since Spinel's
# resolv package only looks up addresses. spikes/srv compares the same code
# with Ruby's Resolv::DNS, which the gem uses.
#
# Unlike Resolv::DNS, a lookup that fails raises instead of answering no
# records, and the names are taken as complete, without /etc/resolv.conf's
# search domains.
require "socket"

module Mongo
  module Srv
    # A lookup that got no usable answer, and why. Mongo::URI turns it into
    # the error the program sees.
    class DNSError < StandardError
    end

    # One server an SRV record names.
    class SRVRecord
      attr_reader :target, :port, :priority, :weight

      def initialize(target, port, priority, weight)
        @target = target
        @port = port
        @priority = priority
        @weight = weight
      end
    end

    # One answer from the message: its owner, type, and where its data is.
    class Answer
      attr_reader :name, :type, :from, :size

      def initialize(name, type, from, size)
        @name = name
        @type = type
        @from = from
        @size = size
      end
    end

    # Reads one DNS message. Every read is bounds-checked: the bytes come off
    # the network.
    class Message
      attr_reader :answers

      def initialize(bytes)
        @bytes = bytes
        @at = 12
        @answers = [Answer.new("", 0, 0, 0)]
        @answers.clear
        raise DNSError, "short message" if bytes.bytesize < 12
      end

      def id = u16(0)
      def response? = (u16(2) & 0x8000) != 0
      def truncated? = (u16(2) & 0x0200) != 0
      def rcode = u16(2) & 0x000f

      # The question must be the one that was asked. A server that can't
      # read a query may refuse it without repeating the question.
      def answers?(id, name, type)
        return false unless self.id == id && response?
        return rcode != 0 if u16(4) == 0
        return false unless u16(4) == 1
        asked = read_name(12)
        asked.downcase == name.downcase && u16(@at) == type && u16(@at + 2) == 1
      end

      def parse
        @at = 12
        u16(4).times do
          read_name(@at)
          @at += 4
        end
        u16(6).times do
          name = read_name(@at)
          type = u16(@at)
          klass = u16(@at + 2)
          size = u16(@at + 8)
          from = @at + 10
          raise DNSError, "record runs past the message" if from + size > @bytes.bytesize
          @answers << Answer.new(name, type, from, size) if klass == 1
          @at = from + size
        end
      end

      def u8(at)
        raise DNSError, "short message" if at >= @bytes.bytesize
        @bytes.getbyte(at)
      end

      def u16(at) = (u8(at) << 8) | u8(at + 1)

      # The name at `at`, leaving @at after it. A pointer may only go back, so
      # a loop ends, and a name is at most 255 bytes, so a long chain of them
      # ends soon.
      def read_name(at)
        labels = [""]
        labels.clear
        limit = at
        after = -1
        length = 1
        hops = 0
        while (size = u8(at)) != 0
          if size >= 0xc0
            after = at + 2 if after < 0
            at = u16(at) & 0x3fff
            hops += 1
            raise DNSError, "bad compression pointer" if at >= limit || hops > 127
            limit = at
          elsif size >= 0x40
            raise DNSError, "bad label"
          else
            raise DNSError, "short message" if at + 1 + size > @bytes.bytesize
            length += 1 + size
            raise DNSError, "name too long" if length > 255
            labels << @bytes.byteslice(at + 1, size)
            at += 1 + size
          end
        end
        @at = after < 0 ? at + 1 : after
        labels.join(".")
      end

      def srv(answer)
        from = answer.from
        raise DNSError, "bad SRV record" if answer.size < 7
        target = data_name(answer, 6)
        SRVRecord.new(target, u16(from + 4), u16(from), u16(from + 2))
      end

      # The name that ends an answer's data, which it must fill.
      def data_name(answer, skip)
        name = read_name(answer.from + skip)
        raise DNSError, "name doesn't fit its record" unless @at == answer.from + answer.size
        name
      end

      # A TXT record is a list of strings, which MongoDB joins.
      def txt(answer)
        strings = [""]
        strings.clear
        at = answer.from
        last = at + answer.size
        while at < last
          size = u8(at)
          raise DNSError, "string runs past its record" if at + 1 + size > last
          strings << @bytes.byteslice(at + 1, size)
          at += 1 + size
        end
        strings.join.force_encoding("UTF-8")
      end
    end

    class Resolver
      CNAME = 5
      TXT = 16
      SRV = 33
      RESEND = 2.0 # seconds before asking again, as UDP can lose a packet

      # Without the file, or a nameserver in it, one on this machine, as libc.
      def self.nameservers(path = "/etc/resolv.conf")
        hosts = [""]
        hosts.clear
        text = File.exist?(path) ? File.read(path) : ""
        text.each_line do |line|
          words = line.split
          hosts << words[1] if words.length > 1 && words[0] == "nameserver"
        end
        hosts << "127.0.0.1" if hosts.empty?
        hosts
      end

      # timeout is in seconds, for each nameserver.
      def initialize(timeout, hosts = Resolver.nameservers, port = 53)
        @hosts = hosts
        @port = port
        @timeout = timeout
      end

      def srv(name)
        message = ask(name, SRV)
        records = [SRVRecord.new("", 0, 0, 0)]
        records.clear
        matching(message, name, SRV).each { |answer| records << message.srv(answer) }
        records
      end

      def txt(name)
        message = ask(name, TXT)
        records = [""]
        records.clear
        matching(message, name, TXT).each { |answer| records << message.txt(answer) }
        records
      end

      private

      # The answers of that type for the name, or for what its CNAMEs lead to.
      def matching(message, name, type)
        found = [Answer.new("", 0, 0, 0)]
        found.clear
        8.times do
          message.answers.each { |a| found << a if a.type == type && a.name.downcase == name.downcase }
          break unless found.empty?
          cname = message.answers.find { |a| a.type == CNAME && a.name.downcase == name.downcase }
          break if cname.nil?
          name = message.data_name(cname, 0)
        end
        found
      end

      def ask(name, type)
        error = "no nameserver"
        @hosts.each do |host|
          begin
            message = exchange(host, name, type)
            if message.rcode == 0 || message.rcode == 3 # no error, or no such name
              message.parse
              # Read here too, so a damaged record goes on to the next server.
              matching(message, name, type).each { |a| type == SRV ? message.srv(a) : message.txt(a) }
              return message
            end
            error = "#{host} answered with code #{message.rcode}"
          rescue DNSError, SystemCallError, SocketError, IOError => e
            error = "#{host}: #{e.message}"
          end
        end
        raise DNSError, error
      end

      def exchange(host, name, type)
        id = rand(65536)
        query = build(id, name, type)
        deadline = now + @timeout
        message = over_udp(host, query, id, name, type, deadline)
        message = over_tcp(host, query, id, name, type, deadline) if message.truncated?
        message
      end

      def build(id, name, type)
        query = [id, 0x0100, 1, 0, 0, 0].pack("n6")
        name.split(".").each do |label|
          raise DNSError, "bad name" if label.empty? || label.bytesize > 63
          query << [label.bytesize].pack("C") << label.b
        end
        raise DNSError, "bad name" if query.bytesize > 12 + 254
        query << [0, type, 1].pack("Cnn")
        query
      end

      # A reply that isn't to this question is skipped, not trusted.
      # write sends one datagram, as send does. Spinel d51d9c8d can't call a
      # socket's send if a class in the program defines a send.
      def over_udp(host, query, id, name, type, deadline)
        socket = UDPSocket.new(host.include?(":") ? Socket::AF_INET6 : Socket::AF_INET)
        begin
          socket.connect(host, @port)
          socket.write(query)
          while (left = deadline - now) > 0
            unless socket.wait_readable(left < RESEND ? left : RESEND)
              socket.write(query)
              next
            end
            message = reply_to(socket.recv(4096), id, name, type)
            return message unless message.nil?
          end
          raise DNSError, "timed out"
        ensure
          socket.close
        end
      end

      def reply_to(bytes, id, name, type)
        message = Message.new(bytes)
        message.answers?(id, name, type) ? message : nil
      rescue DNSError
        nil
      end

      def over_tcp(host, query, id, name, type, deadline)
        socket = Socket.new(host.include?(":") ? Socket::AF_INET6 : Socket::AF_INET, Socket::SOCK_STREAM, 0)
        begin
          connect(socket, host, deadline)
          socket.write([query.bytesize].pack("n") + query)
          head = read_exactly(socket, 2, deadline)
          size = (head.getbyte(0) << 8) | head.getbyte(1)
          message = Message.new(read_exactly(socket, size, deadline))
          raise DNSError, "answered another question" unless message.answers?(id, name, type)
          message
        ensure
          socket.close
        end
      end

      # A connect that keeps to the deadline. The address is built here because
      # the pinned Spinel can't pass sockaddr_in's String on to another method.
      def connect(socket, host, deadline)
        return if socket.connect_nonblock(Socket.sockaddr_in(@port, host), exception: false) == 0
        left = deadline - now
        raise DNSError, "timed out" if left <= 0 || IO.select(nil, [socket], nil, left).nil?
        code = socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_ERROR).int
        raise DNSError, "no TCP connection for a long reply (error " + code.to_s + ")" if code != 0
      end

      def read_exactly(socket, size, deadline)
        bytes = "".b
        while bytes.bytesize < size
          left = deadline - now
          raise DNSError, "timed out" if left <= 0 || !socket.wait_readable(left)
          bytes << socket.readpartial(size - bytes.bytesize)
        end
        bytes
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
