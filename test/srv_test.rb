# The DNS side of mongodb+srv: Mongo::Srv::Resolver against a DNS server
# in this process (test/support/dns_server.rb), over UDP and TCP, with
# forged, damaged, lost and refused replies, and what Mongo::URI raises
# when a lookup fails, which is where it differs from the gem. uri_test has
# the rules for the records themselves. Dual-runtime.
require "mongo/uri"
require_relative "support/dns_server"

def resolver(timeout)
  Mongo::Srv::Resolver.new(timeout, ["127.0.0.1"], PORT)
end

def failed(what, e)
  puts what + ": " + e.class.to_s + ": " + e.message
end

resolver(5.0).srv("_mongodb._tcp.cluster0.example.net").each do |r|
  puts "srv " + r.target + ":" + r.port.to_s + " priority=" + r.priority.to_s + " weight=" + r.weight.to_s
end
big = resolver(5.0).srv("big.example.net")
puts "over tcp: " + big.length.to_s + " records, the last " + big[big.length - 1].target
["cluster0", "alias", "missing", "nothing", "lossy"].each do |n|
  puts "txt " + n + ": " + resolver(5.0).txt(n + ".example.net").inspect
end
["notarget", "shortsrv"].each do |n|
  begin
    puts "srv " + n + ": " + resolver(0.3).srv(n + ".example.net").length.to_s
  rescue Mongo::Srv::DNSError => e
    failed("srv " + n, e)
  end
end
["broken", "refused", "formerr", "loop", "overrun", "cut", "longname", "silent", "a" * 64, ("a" * 60 + ".") * 5].each do |n|
  begin
    puts "txt " + n + ": " + resolver(0.3).txt(n + ".example.net").inspect
  rescue Mongo::Srv::DNSError => e
    failed("txt " + n, e)
  end
end
begin
  Mongo::Srv::Resolver.new(1.0, [""].drop(1), PORT).txt("cluster0.example.net")
rescue Mongo::Srv::DNSError => e
  failed("no nameserver", e)
end
# The second nameserver answers when the first doesn't.
puts "second nameserver: " + Mongo::Srv::Resolver.new(0.3, ["256.0.0.1", "127.0.0.1"], PORT).txt("cluster0.example.net").inspect

puts "no resolv.conf: " + Mongo::Srv::Resolver.nameservers("/nonexistent/resolv.conf").inspect

# A long reply, and nothing listening on TCP.
NO_TCP = dns_socket(0)
Thread.new do
  while true
    query, from = NO_TCP.recvfrom(512)
    dns_send(NO_TCP.addr[1], query.byteslice(0, 2) + [0x8380, 1, 0, 0, 0].pack("n5") + query.byteslice(12, query.bytesize - 12), from)
  end
end
begin
  Mongo::Srv::Resolver.new(1.0, ["127.0.0.1"], NO_TCP.addr[1]).txt("cluster0.example.net")
rescue Mongo::Srv::DNSError => e
  puts "no tcp: " + e.message.sub(/\d+\)/, "N)")
end

u = Mongo::URI.get("mongodb+srv://u:p@cluster0.example.net/railyard", {}, resolver(5.0))
puts "uri: " + u.servers.join(",") + " auth_source=" + u.client_options[:auth_source].to_s

# DNS answers the SRV lookup, or not, and never the TXT one.
class HalfResolver
  def initialize(srv_works)
    @srv_works = srv_works
  end

  def srv(name)
    raise Mongo::Srv::DNSError, "127.0.0.1: timed out" unless @srv_works
    [Mongo::Srv::SRVRecord.new("a.example.net", 1, 0, 0), Mongo::Srv::SRVRecord.new("b.example.net", 2, 0, 0),
     Mongo::Srv::SRVRecord.new("c.example.net", 3, 0, 0)]
  end

  def txt(name)
    raise Mongo::Srv::DNSError, "127.0.0.1 answered with code 2" if name == "h.example.net"
    [""].drop(1)
  end
end

[false, true].each do |srv_works|
  begin
    Mongo::URI.get("mongodb+srv://h.example.net", {}, HalfResolver.new(srv_works))
  rescue Mongo::Error => e
    failed("uri", e)
  end
end

# A label can hold a dot of its own.
class DottedResolver
  def srv(name)
    [Mongo::Srv::SRVRecord.new("a..example.net", 1, 0, 0)]
  end

  def txt(name)
    [""].drop(1)
  end
end

begin
  Mongo::URI.get("mongodb+srv://h.example.net", {}, DottedResolver.new)
rescue Mongo::Error::InvalidURI => e
  puts "dots: " + e.message.split("\n")[1]
end

# Names that aren't host names, and a TXT record that isn't text. A NUL
# would end the name early in a compiled program, at another host.
class OddResolver
  def initialize(target, text)
    @target = target
    @text = text
  end

  def srv(name)
    [Mongo::Srv::SRVRecord.new(@target, 1, 0, 0)]
  end

  def txt(name)
    [@text]
  end
end

[["127.0.0.1\0.example.net", "authSource=a"], ["a b.example.net", "authSource=a"], ["a:1.example.net", "authSource=a"],
 ["a.example.net", "\xff=x"]].each do |odd|
  begin
    puts "odd: " + Mongo::URI.get("mongodb+srv://h.example.net", {}, OddResolver.new(odd[0], odd[1])).servers.inspect
  rescue Mongo::Error => e
    puts "odd: " + e.class.to_s + ": " + e.message.split("\n").first(2).join(" | ")
  end
end

two = Mongo::URI.get("mongodb+srv://ok.example.net/?srvMaxHosts=2", {}, HalfResolver.new(true)).servers
puts "srvMaxHosts=2: " + two.uniq.length.to_s + " servers"
