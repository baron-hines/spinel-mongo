# Live: TLS, against a mongod started with --tlsMode requireTLS and a
# certificate for the name localhost from a CA made for the test
# (test/support/tls_certs.sh). A client that trusts that CA connects to
# localhost, by options and by URI; one that connects to 127.0.0.1 is
# refused for the name, even when it allows invalid hostnames (as the
# gem refuses it); one that
# trusts another CA is refused unless it skips verification; one
# without TLS is refused; and a read past socket_timeout times out over
# TLS as over TCP. Spinel-only (the committed .expected keeps spin test
# from running it under CRuby); oracle/tls_live.rb runs the same flow
# through the mongo gem.
require "mongo"
require "mongo/tls"
require_relative "support/live_mongod"

PORT = 27326
CERTS = "build/live/tls-certs"
CA = CERTS + "/ca.pem"
OTHER_CA = CERTS + "/other-ca.pem"

live_sh("sh test/support/tls_certs.sh " + CERTS)
live_mongod_start("tls", PORT, "--tlsMode requireTLS --tlsCertificateKeyFile " + CERTS + "/server.pem" \
                               " --tlsCAFile " + CA + " --tlsAllowConnectionsWithoutCertificates")

def ping(label, host, options)
  opts = { database: "admin", server_selection_timeout: 2, connect_timeout: 2 }
  options.each { |k, v| opts[k] = v }
  begin
    c = Mongo::Client.new([host + ":" + PORT.to_s], opts)
    puts label + ": ping ok=" + c.database.command(ping: 1).ok?.to_s
    c.close
  rescue Mongo::Error::NoServerAvailable => e
    puts label + ": " + e.class.to_s
  end
end

client = Mongo::Client.new(["localhost:" + PORT.to_s], database: "tls_live", ssl: true, ssl_ca_cert: CA)
coll = client[:locomotives]
coll.drop
coll.insert_one({ "_id" => 1, "name" => "Big Boy" })
coll.insert_many([{ "_id" => 2, "name" => "Mallard" }, { "_id" => 3, "name" => "x" * 100_000 }])
names = []
coll.find({}, sort: { "_id" => 1 }, batch_size: 1).each { |d| names.push(d["name"].to_s.length > 20 ? "long" : d["name"].to_s) }
puts "verified: " + names.join(",") + " count " + coll.count_documents.to_s
client.close

uri = "mongodb://localhost:" + PORT.to_s + "/tls_live?tls=true&tlsCAFile=" + CA.gsub("/", "%2F")
puts "by URI: count " + Mongo::Client.new(uri)[:locomotives].count_documents.to_s

ping("trusted CA, by name", "localhost", { ssl: true, ssl_ca_cert: CA })
ping("trusted CA, by address", "127.0.0.1", { ssl: true, ssl_ca_cert: CA })
ping("trusted CA, by address, invalid hostnames allowed", "127.0.0.1",
     { ssl: true, ssl_ca_cert: CA, ssl_verify_hostname: false })
ping("another CA", "localhost", { ssl: true, ssl_ca_cert: OTHER_CA })
ping("another CA, invalid certificates allowed", "localhost",
     { ssl: true, ssl_ca_cert: OTHER_CA, ssl_verify_certificate: false })
ping("another CA, insecure", "127.0.0.1", { ssl: true, ssl_ca_cert: OTHER_CA, ssl_verify: false })
ping("the system's CAs", "localhost", { ssl: true })
ping("without TLS", "localhost", { ssl: false })

slow = Mongo::Client.new(["localhost:" + PORT.to_s], database: "admin", ssl: true, ssl_ca_cert: CA, socket_timeout: 1)
t0 = live_now
begin
  slow.database.command(sleep: 1, secs: 3, lock: "none")
  puts "sleep: no error"
rescue Mongo::Error::SocketTimeoutError => e
  took = live_now - t0
  puts "sleep past socket_timeout 1: " + e.class.to_s + " after 1s=" + (took >= 0.9 && took < 2.0).to_s
end
puts "the next command reconnects: ping ok=" + slow.database.command(ping: 1).ok?.to_s
slow.close
live_mongod_stop("tls")
