# Twin of test/tls_live_test.rb through the mongo gem. It starts its own
# mongod with --tlsMode requireTLS, three ports after the shared one,
# with certificates from test/support/tls_certs.sh, and stops it at the
# end.
require "mongo"
Mongo::Logger.logger.level = Logger::FATAL

port = (ARGV.length > 0 ? ARGV[0].to_i : 27217) + 3
dir = "build/oracle/tls_live"
certs = "build/oracle/tls-certs"
ca = certs + "/ca.pem"
other_ca = certs + "/other-ca.pem"
system("sh test/support/tls_certs.sh #{certs}") or abort("oracle: no certificates")
system("rm -rf #{dir} && mkdir -p #{dir}/db")
system("mongod --port #{port} --bind_ip 127.0.0.1 --dbpath #{dir}/db --fork --logpath #{dir}/mongod.log " \
       "--wiredTigerCacheSizeGB 0.25 --setParameter enableTestCommands=1 --tlsMode requireTLS " \
       "--tlsCertificateKeyFile #{certs}/server.pem --tlsCAFile #{ca} " \
       "--tlsAllowConnectionsWithoutCertificates > /dev/null 2>&1") or abort("oracle: TLS mongod did not start")
at_exit { system("mongod --shutdown --dbpath #{dir}/db > /dev/null 2>&1") }

def now
  Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

define_method(:ping) do |label, host, options|
  opts = { database: "admin", server_selection_timeout: 2, connect_timeout: 2 }.merge(options)
  begin
    c = Mongo::Client.new(["#{host}:#{port}"], opts)
    puts label + ": ping ok=" + c.database.command(ping: 1).ok?.to_s
    c.close
  rescue Mongo::Error::NoServerAvailable => e
    puts label + ": " + e.class.to_s
  end
end

client = Mongo::Client.new(["localhost:#{port}"], database: "tls_live", ssl: true, ssl_ca_cert: ca)
coll = client[:locomotives]
coll.drop
coll.insert_one({ "_id" => 1, "name" => "Big Boy" })
coll.insert_many([{ "_id" => 2, "name" => "Mallard" }, { "_id" => 3, "name" => "x" * 100_000 }])
names = []
coll.find({}, sort: { "_id" => 1 }, batch_size: 1).each { |d| names.push(d["name"].to_s.length > 20 ? "long" : d["name"].to_s) }
puts "verified: " + names.join(",") + " count " + coll.count_documents.to_s
client.close

uri = "mongodb://localhost:#{port}/tls_live?tls=true&tlsCAFile=" + ca.gsub("/", "%2F")
puts "by URI: count " + Mongo::Client.new(uri)[:locomotives].count_documents.to_s

ping("trusted CA, by name", "localhost", { ssl: true, ssl_ca_cert: ca })
ping("trusted CA, by address", "127.0.0.1", { ssl: true, ssl_ca_cert: ca })
ping("trusted CA, by address, invalid hostnames allowed", "127.0.0.1",
     { ssl: true, ssl_ca_cert: ca, ssl_verify_hostname: false })
ping("another CA", "localhost", { ssl: true, ssl_ca_cert: other_ca })
ping("another CA, invalid certificates allowed", "localhost",
     { ssl: true, ssl_ca_cert: other_ca, ssl_verify_certificate: false })
ping("another CA, insecure", "127.0.0.1", { ssl: true, ssl_ca_cert: other_ca, ssl_verify: false })
ping("the system's CAs", "localhost", { ssl: true })
ping("without TLS", "localhost", { ssl: false })

slow = Mongo::Client.new(["localhost:#{port}"], database: "admin", ssl: true, ssl_ca_cert: ca, socket_timeout: 1)
t0 = now
begin
  slow.database.command(sleep: 1, secs: 3, lock: "none")
  puts "sleep: no error"
rescue Mongo::Error::SocketTimeoutError => e
  took = now - t0
  puts "sleep past socket_timeout 1: " + e.class.to_s + " after 1s=" + (took >= 0.9 && took < 2.0).to_s
end
puts "the next command reconnects: ping ok=" + slow.database.command(ping: 1).ok?.to_s
slow.close
