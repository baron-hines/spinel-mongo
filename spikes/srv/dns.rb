# SRV and TXT lookups in plain Ruby over UDPSocket, for Spinel, whose
# resolv package only looks up addresses. A spike: README.md has the answer.
require "socket"

module SrvSpike
  class DNSError < StandardError
  end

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

    # The question must be the one that was asked.
    def answers?(id, name, type)
      return false unless self.id == id && response? && u16(4) == 1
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
    # a loop ends.
    def read_name(at)
      labels = [""]
      labels.clear
      limit = at
      after = -1
      while (size = u8(at)) != 0
        if size >= 0xc0
          after = at + 2 if after < 0
          at = u16(at) & 0x3fff
          raise DNSError, "bad compression pointer" if at >= limit
          limit = at
        elsif size >= 0x40
          raise DNSError, "bad label"
        else
          raise DNSError, "short message" if at + 1 + size > @bytes.bytesize
          labels << @bytes.byteslice(at + 1, size)
          at += 1 + size
        end
      end
      @at = after < 0 ? at + 1 : after
      labels.join(".")
    end

    def srv(answer)
      from = answer.from
      SRVRecord.new(read_name(from + 6), u16(from + 4), u16(from), u16(from + 2))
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
      strings.join
    end
  end

  class Resolver
    CNAME = 5
    TXT = 16
    SRV = 33

    def self.nameservers(path = "/etc/resolv.conf")
      hosts = [""]
      hosts.clear
      File.read(path).each_line do |line|
        words = line.split
        hosts << words[1] if words.length > 1 && words[0] == "nameserver"
      end
      hosts
    end

    def initialize(hosts, port, timeout)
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
        name = message.read_name(cname.from)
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
            return message
          end
          error = "#{host} answered with code #{message.rcode}"
        rescue DNSError, SystemCallError, IOError => e
          error = "#{host}: #{e.message}"
        end
      end
      raise DNSError, error
    end

    def exchange(host, name, type)
      id = rand(65536)
      query = build(id, name, type)
      message = over_udp(host, query, id, name, type)
      message = over_tcp(host, query, id, name, type) if message.truncated?
      message
    end

    def build(id, name, type)
      query = [id, 0x0100, 1, 0, 0, 0].pack("n6")
      name.split(".").each do |label|
        raise DNSError, "bad name" if label.empty? || label.bytesize > 63
        query << [label.bytesize].pack("C") << label.b
      end
      query << [0, type, 1].pack("Cnn")
      query
    end

    # A reply that isn't to this question is skipped, not trusted.
    def over_udp(host, query, id, name, type)
      socket = UDPSocket.new(host.include?(":") ? Socket::AF_INET6 : Socket::AF_INET)
      begin
        socket.connect(host, @port)
        socket.send(query, 0)
        deadline = now + @timeout
        while (left = deadline - now) > 0
          break unless socket.wait_readable(left)
          message = Message.new(socket.recv(4096))
          return message if message.answers?(id, name, type)
        end
        raise DNSError, "timed out"
      ensure
        socket.close
      end
    end

    def over_tcp(host, query, id, name, type)
      socket = TCPSocket.new(host, @port)
      begin
        socket.write([query.bytesize].pack("n") + query)
        deadline = now + @timeout
        head = read_exactly(socket, 2, deadline)
        size = (head.getbyte(0) << 8) | head.getbyte(1)
        message = Message.new(read_exactly(socket, size, deadline))
        raise DNSError, "answered another question" unless message.answers?(id, name, type)
        message
      ensure
        socket.close
      end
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
