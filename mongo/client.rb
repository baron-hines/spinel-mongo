# Mongo::Client, the gem's entry point: a seed list of one or more
# servers, given as a mongodb:// or mongodb+srv:// URI or as
# ["host:port", ...], and the options a program passes it. The connection
# is opened on first use, not here, as the gem connects in the background.
# Mongo::Server finds the primary among the seeds.
require "mongo/errors"
require "mongo/uri"
require "mongo/server"
require "mongo/database"

module Mongo
  class Client
    DEFAULT_PORT = 27017

    # options, as the gem's: database (default "admin"), user, password,
    # auth_source (default the database option, then "admin"), auth_mech
    # (:scram256 or :scram; by default chosen from the server's list),
    # app_name, connect_timeout (default 10 seconds), socket_timeout
    # (default none), direct_connection (talk to the one seed given,
    # whatever it is), replica_set (use only members of that set), and
    # TLS: ssl (or tls), ssl_ca_cert, ssl_verify, ssl_verify_certificate
    # and ssl_verify_hostname, which need require "mongo/tls". The gem's
    # other options are ignored.
    #
    # A URI's options come first and options given here override them,
    # as in the gem. The URI's hosts, user, password and database go in
    # as the matching options. A mongodb+srv URI's servers are looked up
    # here, once, and TLS is on for them.
    #
    # shared is internal: Client#use passes its Server so the new client
    # shares the connection.
    def initialize(addresses_or_uri, options = {}, shared = nil)
      hosts = []
      srv = false
      if addresses_or_uri.is_a?(String)
        srv = addresses_or_uri.start_with?("mongodb+srv://")
        uri = Mongo::URI.get(addresses_or_uri, options, default_resolver)
        hosts = uri.servers
        options = Client.layer(uri.client_options, options)
      else
        addresses_or_uri.each { |a| hosts.push(a.to_s) }
      end
      raise ArgumentError, "No hosts given" if hosts.length == 0
      if options[:direct_connection] == true && hosts.length > 1
        raise ArgumentError, "direct_connection=true cannot be used with multiple seeds"
      end
      raise ArgumentError, "load_balanced=true is not supported" if options[:load_balanced] == true
      # Client#use passes the options of a client that was checked already.
      Client.check_srv(options, srv) if shared.nil?
      Client.check_auth(options)
      @hosts = hosts
      @options = options
      db = options[:database]
      @database_name = db.nil? ? "admin" : db.to_s
      if shared.nil?
        @server = Client.open_server(hosts, options, @database_name, default_connector)
      else
        @server = shared
      end
    end

    # What looks up a mongodb+srv URI: nil for DNS. Tests define their own.
    def default_resolver
      nil
    end

    # Options from a URI with the program's on top. Not named merge: a
    # class method by that name is called with one argument once compiled
    # (Spinel 7181da6; see the README's Spinel notes).
    def self.layer(base, over)
      opts = {}
      base.each { |k, v| opts[k] = v }
      over.each { |k, v| opts[k] = v }
      opts
    end

    # The gem's checks of the SRV options, with its messages.
    def self.check_srv(options, srv)
      most = options[:srv_max_hosts]
      if most.is_a?(Integer) && most > 0 && !options[:replica_set].nil?
        raise ArgumentError, ":srv_max_hosts > 0 cannot be used with :replica_set option"
      end
      return nil if srv
      raise ArgumentError, ":srv_max_hosts cannot be used on non-SRV URI" unless most.nil?
      unless options[:srv_service_name].nil?
        raise ArgumentError, ":srv_service_name cannot be used on non-SRV URI"
      end
      nil
    end

    # The gem's checks of the credentials, made before connecting, with
    # its messages. A mechanism other than SCRAM's two raises
    # InvalidMechanism.
    def self.check_auth(options)
      user = options[:user]
      source = options[:auth_source]
      mech = options[:auth_mech]
      if mech.nil?
        if !user.nil? && user.to_s == ""
          raise Mongo::Auth::InvalidConfiguration, "Empty username is not supported for default auth mechanism"
        end
        if !source.nil? && source.to_s == ""
          raise Mongo::Auth::InvalidConfiguration, "Auth source cannot be empty for default auth mechanism"
        end
        return nil
      end
      Client.mechanism(mech)
      name = mech.to_s
      raise Mongo::Auth::InvalidConfiguration, "Username is required for auth mechanism " + name if user.nil?
      if options[:password].nil?
        raise Mongo::Auth::InvalidConfiguration, "Password is required for auth mechanism " + name
      end
      if !source.nil? && source.to_s == ""
        raise Mongo::Auth::InvalidConfiguration, "Auth source cannot be empty for auth mechanism " + name
      end
      nil
    end

    # Whether the options ask for TLS: the gem's ssl, or tls.
    def self.tls?(options)
      options[:ssl] == true || options[:tls] == true
    end

    def self.open_server(hosts, options, database_name, connector)
      seeds = []
      hosts.each { |h| seeds.push(Mongo::Server.normalize(h)) }
      Mongo::Server.new(connector, seeds, options[:direct_connection] == true, Client.text(options[:replica_set]),
                        Client.text(options[:app_name]),
                        Client.seconds(options[:connect_timeout], 10.0),
                        Client.seconds(options[:socket_timeout], -1.0),
                        Client.text(options[:user]), Client.text(options[:password]),
                        database_name, Client.auth_source(options, database_name),
                        Client.mechanism(options[:auth_mech]))
    end

    def self.text(v)
      v.nil? ? "" : v.to_s
    end

    # A timeout option in seconds, or default when it isn't given; -1.0
    # means none.
    def self.seconds(v, default)
      return default if v.nil?
      return v.to_f if v.is_a?(Float) || v.is_a?(Integer)
      default
    end

    def self.auth_source(options, database_name)
      source = options[:auth_source]
      source.nil? ? database_name : source.to_s
    end

    # The SCRAM name of the gem's auth_mech symbol, or "" to choose.
    def self.mechanism(v)
      return "" if v.nil?
      return Mongo::Scram::SHA256 if v == :scram256
      return Mongo::Scram::SHA1 if v == :scram
      raise Mongo::Auth::InvalidMechanism.new(v.inspect)
    end

    # The Database named by the database option.
    def database
      Mongo::Database.new(self, @database_name)
    end

    # A collection of the client's database.
    def [](name)
      database[name]
    end

    # A client for another database, on the same connection.
    def use(name)
      c = Client.new(@hosts, @options, @server)
      c.switch_database(name.to_s)
      c
    end

    def switch_database(name)
      @database_name = name
      nil
    end

    # Closes the connection. The client opens a new one if it is used
    # again, as the gem's does.
    def close
      @server.close
      true
    end

    # The Server, for Database and Collection.
    def server
      @server
    end
  end
end
