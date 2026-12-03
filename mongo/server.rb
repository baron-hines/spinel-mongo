# The server a client talks to, and its one connection. The connection
# is opened on first use (connect, hello, then SCRAM when there are
# credentials) and opened again for the next command after it breaks.
# Clients made with Client#use share their Server, so they share the
# connection, as the gem's share their cluster.
#
# Opening it selects a server from the seed list: the seeds in order,
# then the members earlier hello replies named. The first one that is
# a standalone server (or a mongos), or a replica set's writable
# primary, is used; a secondary's hello names the primary, which is
# tried next. With direct_connection the one seed is used whatever it
# is. Every command goes to that server: there is no monitoring thread
# and no read preference.
#
# A Mutex guards opening the connection, so threads that share a client
# share one connection. Before each use the connection is checked: one
# the server has closed since its last reply (a restart, an idle
# timeout, a step-down) is replaced before anything is sent on it, and
# so is one inherited across a fork, whose socket belongs to the parent.
#
# A reply that says the server is no longer the primary (or is shutting
# down) drops the connection, so the next command selects again. When
# the reply also says the server ran nothing (codes 10107, 13435 and
# 13436), command, command_seq and round_trip_encoded send the command
# once more on the server selected, as the gem's retryable reads and
# writes do.
#
# Connecting goes through a connector duck, open(host, port,
# connect_timeout, socket_timeout), which returns a transport. On Spinel
# that is Mongo::Connector, in mongo/transport.rb, or Mongo::TLSConnector
# in mongo/tls.rb; tests pass their own.
require "mongo/connection"

module Mongo
  class Server
    DEFAULT_PORT = 27017
    # NotWritablePrimary, NotPrimaryNoSecondaryOk and
    # NotPrimaryOrSecondary: the server refused before running anything.
    NOT_PRIMARY = [10107, 13435, 13436]
    # Those, and InterruptedDueToReplStateChange, PrimarySteppedDown and
    # ShutdownInProgress, after which the command may have run.
    RESELECT = [10107, 13435, 13436, 11602, 189, 91]

    def initialize(connector, seeds, direct, replica_set, app_name, connect_timeout, socket_timeout,
                   user, password, database, auth_source, mechanism)
      @connector = connector
      @seeds = seeds
      @known = []
      @direct = direct
      @replica_set = replica_set
      @app_name = app_name
      @connect_timeout = connect_timeout
      @socket_timeout = socket_timeout
      @user = user
      @password = password
      @database = database
      @auth_source = auth_source
      @mechanism = mechanism
      @connection = nil
      @lock = Mutex.new
      @pid = Process.pid
    end

    # A host as "name:port", with the default port when it has none and
    # an IPv6 address without its brackets. A UNIX socket path raises.
    def self.normalize(host)
      if host.start_with?("/") || host.end_with?(".sock")
        raise ArgumentError, "spinel-mongo doesn't connect over UNIX domain sockets: " + host
      end
      name = host
      port = DEFAULT_PORT
      if host.start_with?("[")
        close = host.index("]")
        raise ArgumentError, "Invalid address: " + host if close.nil?
        name = host[1, close - 1]
        rest = host[close + 1, host.length - close - 1]
        port = rest[1, rest.length - 1].to_i if rest.start_with?(":")
      else
        colon = host.index(":")
        unless colon.nil?
          name = host[0, colon]
          port = host[colon + 1, host.length - colon - 1].to_i if colon + 1 < host.length
        end
      end
      name + ":" + port.to_s
    end

    # The name and the port of a normalized address.
    def self.host_of(address)
      colon = address.rindex(":")
      address[0, colon]
    end

    def self.port_of(address)
      colon = address.rindex(":")
      address[colon + 1, address.length - colon - 1].to_i
    end

    # The first seed, "host:port".
    def address
      @seeds[0]
    end

    # The open connection, or a new one when there is none or the last
    # one broke. A failed selection, handshake or login raises, and the
    # next call tries again.
    def connection
      @lock.lock
      begin
        c = @connection
        # After a fork, closing the child's copy of the socket sends
        # nothing, so the parent's connection is left as it was.
        c.close if !c.nil? && (@pid != Process.pid || c.stale?)
        return c if !c.nil? && !c.closed?
        @connection = nil
        @pid = Process.pid
        c = select_connection
        c.authenticate(@user, @password, @database, @auth_source, @mechanism) if @user != ""
        @connection = c
        c
      ensure
        @lock.unlock
      end
    end

    # A connection to address that has done its handshake.
    def open_at(address)
      transport = @connector.open(Server.host_of(address), Server.port_of(address), @connect_timeout, @socket_timeout)
      c = Mongo::Connection.new(transport, address)
      c.handshake(@app_name, @user == "" ? "" : @auth_source + "." + @user)
      c
    end

    # Server selection, without waiting: the first usable server among
    # the seeds and the members learned from hello, or NoServerAvailable.
    # With one address to try, its own error is raised, as with one
    # server before seed lists.
    def select_connection
      queue = []
      @seeds.each { |a| queue.push(a) }
      @known.each { |a| queue.push(a) unless queue.include?(a) } unless @direct
      tried = []
      reason = ""
      i = 0
      while i < queue.length
        address = queue[i]
        i += 1
        next if tried.include?(address)
        tried.push(address)
        c = nil
        if queue.length == 1
          c = open_at(address)
        else
          begin
            c = open_at(address)
          rescue Mongo::Error => e
            reason = e.message
          end
        end
        next if c.nil?
        return c if @direct
        hello = c.hello
        set = hello["setName"]
        if set.is_a?(String)
          learn(hello["hosts"], queue)
          learn(hello["passives"], queue)
          if @replica_set != "" && set != @replica_set
            reason = address + " is a member of replica set " + set + ", not " + @replica_set
          elsif hello["isWritablePrimary"] == true
            return c
          else
            primary = hello["primary"]
            if primary.is_a?(String)
              named = Server.normalize(primary)
              queue.insert(i, named) unless tried.include?(named)
            end
            reason = address + " is not the primary"
          end
        elsif hello["isreplicaset"] == true
          reason = address + " is a replica set member that hasn't been initiated"
        elsif @replica_set != ""
          reason = address + " is not a member of replica set " + @replica_set
        else
          return c
        end
        c.close
      end
      raise Mongo::Error::NoServerAvailable, "No server is available among " + tried.join(", ") +
                                             (reason == "" ? "" : ": " + reason)
    end

    # Remembers the members a hello names, and queues the new ones.
    def learn(hosts, queue)
      return nil unless hosts.is_a?(Array)
      hosts.each do |h|
        if h.is_a?(String)
          a = Server.normalize(h)
          @known.push(a) unless @known.include?(a)
          queue.push(a) unless queue.include?(a)
        end
      end
      nil
    end

    # Drops c after a reply with code, when the code says the server is
    # no longer the primary, so the next command selects again. Whether
    # the command can be sent again: the server ran nothing.
    def after_failure(c, code)
      return false unless code.is_a?(Integer) && RESELECT.include?(code)
      c.close
      NOT_PRIMARY.include?(code)
    end

    # Connection#command on the primary.
    def command(body)
      command_seq(body, "", [])
    end

    # Connection#command_seq on the primary, sent again once after a
    # "not primary" refusal.
    def command_seq(body, seq_id, docs)
      c = connection
      again = false
      reply = BSON::Document.new
      begin
        reply = c.command_seq(body, seq_id, docs)
      rescue Mongo::Error::OperationFailure => e
        raise e unless after_failure(c, e.code)
        again = true
      end
      reply = connection.command_seq(body, seq_id, docs) if again
      reply
    end

    # Connection#round_trip_encoded on the primary, sent again once after
    # a "not primary" refusal. The reply is returned failed or not.
    def round_trip_encoded(body, seq_id, encoded_docs)
      c = connection
      reply = c.round_trip_encoded(body, seq_id, encoded_docs)
      if reply["ok"] != 1 && after_failure(c, reply["code"])
        reply = connection.round_trip_encoded(body, seq_id, encoded_docs)
      end
      reply
    end

    def close
      @lock.lock
      begin
        c = @connection
        c.close unless c.nil?
        @connection = nil
      ensure
        @lock.unlock
      end
      nil
    end
  end
end
