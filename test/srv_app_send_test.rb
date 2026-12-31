# A mongodb+srv:// lookup in a program whose own class has a method named
# send, as a web socket's does. On Spinel d51d9c8d and f70fa4ba, though not
# on the one CI pins, that made UDPSocket#send raise NoMethodError. SRV and
# TXT, over UDP and TCP, against test/support/dns_server.rb. Dual-runtime.
require "mongo/uri"
require_relative "support/dns_server"

class Chat
  def send(data)
    puts "chat: " + data
  end
end

Chat.new.send("hello")
resolver = Mongo::Srv::Resolver.new(5.0, ["127.0.0.1"], PORT)
resolver.srv("_mongodb._tcp.cluster0.example.net").each { |r| puts "srv " + r.target + ":" + r.port.to_s }
puts "txt " + resolver.txt("cluster0.example.net").inspect
puts "txt sent twice " + resolver.txt("lossy.example.net").inspect
puts "over tcp: " + resolver.srv("big.example.net").length.to_s + " records"
uri = Mongo::URI.get("mongodb+srv://u:p@cluster0.example.net/railyard", {}, resolver)
puts "uri: " + uri.servers.join(",") + " " + uri.client_options[:replica_set].to_s
