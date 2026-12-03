# TLS for spinel-mongo. A program that connects with tls=true (or the
# gem's ssl: true) adds this require beside require "mongo":
#
#   require "mongo"
#   require "mongo/tls"
#
# It is its own entry point because it requires Spinel's openssl
# package, which links libssl and libcrypto into the program, and Spinel
# splices a require in at compile time whatever branch it sits in.
# Programs without TLS stay free of both.
#
# Mongo::TLSTransport is Mongo::Transport with a TLS session over its
# socket: the same timed connect through sp_net, then the handshake and
# every read through the openssl package's SSLSocket, waiting on the
# descriptor with IO.select so connect_timeout bounds the handshake and
# socket_timeout each read. Reading the socket parks the green thread,
# as sp_net's reads do.
#
# The server's certificate is checked against the operating system's
# trust store, or only the CAs in tlsCAFile (ssl_ca_cert), and its name
# against the host the client connects to. tlsAllowInvalidHostnames
# (ssl_verify_hostname: false) skips the name, tlsAllowInvalidCertificates
# (ssl_verify_certificate: false) and tlsInsecure (ssl_verify: false)
# skip both. Client certificates (tlsCertificateKeyFile) aren't
# supported yet; see UNPLANNED_FEATURES.md.
require "socket"
require "openssl"
require "mongo"

module Mongo
  # Opens TLSTransports with one client's TLS options.
  class TLSConnector < Connector
    def initialize(ca_file, verify_certificate, verify_hostname)
      @ca_file = ca_file
      @verify_certificate = verify_certificate
      @verify_hostname = verify_hostname
    end

    # The connector for a client's options, as the gem reads them.
    def self.from_options(options)
      unless options[:ssl_cert].nil?
        raise ArgumentError, "spinel-mongo doesn't send client certificates yet (tlsCertificateKeyFile, ssl_cert)"
      end
      # As the gem reads them: ssl_verify_certificate and
      # ssl_verify_hostname, each ssl_verify when not given.
      verify = options[:ssl_verify] != false
      cert = options[:ssl_verify_certificate]
      host = options[:ssl_verify_hostname]
      ca = options[:ssl_ca_cert]
      Mongo::TLSConnector.new(ca.nil? ? "" : ca.to_s,
                              cert.nil? ? verify : cert != false,
                              host.nil? ? verify : host != false)
    end

    def open(host, port, connect_timeout, socket_timeout)
      Mongo::TLSTransport.new(host, port, connect_timeout, socket_timeout, self)
    end

    def verify_hostname?
      @verify_certificate && @verify_hostname
    end

    # A new SSLContext for one connection. Without tlsCAFile the C side
    # loads the system's trust store; with it, only that file's CAs are
    # trusted, as in the gem.
    def context
      ctx = OpenSSL::SSL::SSLContext.new
      if @verify_certificate
        ctx.verify_mode = OpenSSL::SSL::VERIFY_PEER
        if @ca_file != ""
          store = OpenSSL::X509::Store.new
          TLSConnector.pem_certificates(File.read(@ca_file)).each do |pem|
            store.add_cert(OpenSSL::X509::Certificate.new(pem))
          end
          ctx.cert_store = store
        end
      else
        ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE
      end
      ctx.verify_hostname = verify_hostname?
      ctx
    end

    # Each certificate in a PEM file, which may hold several.
    def self.pem_certificates(text)
      last = "-----END CERTIFICATE-----"
      found = []
      rest = text
      at = rest.index(last)
      until at.nil?
        found.push(rest[0, at + last.length])
        rest = rest[at + last.length, rest.length - at - last.length]
        at = rest.index(last)
      end
      raise ArgumentError, "No certificate found in the TLS CA file" if found.length == 0
      found
    end
  end

  class TLSTransport < Transport
    def initialize(host, port, connect_timeout, socket_timeout, connector)
      super(host, port, connect_timeout, socket_timeout)
      @pid = Process.pid
      @tls_closed = false
      @sock = TCPSocket.for_fd(@fd)
      @ssl = OpenSSL::SSL::SSLSocket.new(@sock, connector.context)
      @ssl.hostname = connector.verify_hostname? ? host : ""
      @ssl.sync_close = true
      limit = connect_timeout.nil? ? -1.0 : connect_timeout.to_f
      deadline = limit < 0 ? -1.0 : TLSTransport.now + limit
      done = false
      begin
        until done
          timed_out = false
          r = @ssl.connect_nonblock(exception: false)
          if r == :wait_readable
            timed_out = !wait_for(true, deadline)
          elsif r == :wait_writable
            timed_out = !wait_for(false, deadline)
          else
            done = true
          end
          if timed_out
            close
            raise Mongo::Error::NoServerAvailable, "No server is available at " + @address +
                                                   ": no TLS handshake within " + limit.to_s + " seconds"
          end
        end
      rescue OpenSSL::SSL::SSLError => e
        close
        raise Mongo::Error::NoServerAvailable, "No server is available at " + @address +
                                               ": the TLS handshake failed (" + e.message + ")"
      end
    end

    def self.now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # Waits until the socket is readable (or writable), and says whether
    # it is: false once the deadline (negative: none) has passed.
    def wait_for(readable, deadline)
      if deadline < 0
        if readable
          IO.select([@sock])
        else
          IO.select(nil, [@sock])
        end
        return true
      end
      left = deadline - TLSTransport.now
      return false if left <= 0
      ready = readable ? IO.select([@sock], nil, nil, left) : IO.select(nil, [@sock], nil, left)
      !ready.nil?
    end

    def write(bytes)
      if @tls_closed
        raise Mongo::Error::SocketError, "Could not write to " + @address
      end
      off = 0
      total = bytes.bytesize
      begin
        while off < total
          off += @ssl.syswrite(off == 0 ? bytes : bytes.byteslice(off, total - off))
        end
      rescue OpenSSL::SSL::SSLError
        close
        raise Mongo::Error::SocketError, "Could not write to " + @address
      end
      nil
    end

    # Up to max bytes, or "" when the server has closed the connection.
    # A read that runs past socket_timeout closes the connection and
    # raises SocketTimeoutError.
    def read_some(max)
      return "".b if @tls_closed
      deadline = @socket_timeout < 0 ? -1.0 : TLSTransport.now + @socket_timeout
      while true
        readable = true
        begin
          case rv = @ssl.sysread_nonblock(max, exception: false)
          when String
            return rv.b
          when :wait_readable
            readable = true
          when :wait_writable
            readable = false
          when nil
            return "".b
          end
        rescue OpenSSL::SSL::SSLError
          close
          return "".b
        end
        unless wait_for(readable, deadline)
          close
          raise Mongo::Error::SocketTimeoutError, "Took more than " + @socket_timeout.to_s +
                                                  " seconds to receive data (for " + @address + ")"
        end
      end
    end

    # Whether the server has closed the connection, found without
    # waiting. A record read here is one nothing asked for, so the
    # connection is no good either way.
    def peer_closed?
      return true if @tls_closed
      open = false
      begin
        case @ssl.sysread_nonblock(1, exception: false)
        when :wait_readable
          open = true
        when :wait_writable
          open = true
        end
      rescue OpenSSL::SSL::SSLError
        open = false
      end
      !open
    end

    # Ends the session with a close_notify and closes the socket. In a
    # forked child the session is the parent's too, so the child only
    # closes its copy of the socket and sends nothing.
    def close
      unless @tls_closed
        @tls_closed = true
        if Process.pid == @pid
          @ssl.sysclose
        else
          @sock.close
        end
        @fd = -1
      end
      nil
    end
  end

  class Client
    # As in mongo/transport.rb, with TLS for a client given tls=true.
    def default_connector
      return Mongo::TLSConnector.from_options(@options) if Client.tls?(@options)
      Mongo::Connector.new
    end
  end
end
