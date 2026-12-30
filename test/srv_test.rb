# The DNS side of mongodb+srv: Mongo::Srv::Resolver against a DNS server
# in this process, over UDP and TCP, with forged, damaged, lost and
# refused replies, and what Mongo::URI raises when a lookup fails, which
# is where it differs from the gem. uri_test has the rules for the records
# themselves. Dual-runtime.
require "mongo/uri"

Q = [0xc00c].pack("n") # a pointer to the question's name

def dns_name(text)
  out = "".b
  text.split(".").each { |l| out << [l.bytesize].pack("C") << l.b }
  out << "\0".b
  out
end

def dns_record(type, data, owner = Q)
  out = "".b
  out << owner << [type, 1, 60, data.bytesize].pack("nnNn") << data
  out
end

def dns_srv(host, port, priority, weight)
  out = [priority, weight, port].pack("n3")
  out << dns_name(host)
  out
end

def dns_txt(strings)
  out = "".b
  strings.each { |s| out << [s.bytesize].pack("C") << s.b }
  out
end

# What the server says to a question: a code and its records.
def dns_answers(name, type)
  return [dns_record(33, dns_srv("shard-00.example.net", 27017, 1, 5)), dns_record(33, dns_srv("shard-01.example.net", 27018, 2, 5))] if name == "_mongodb._tcp.cluster0.example.net" && type == 33
  return [dns_record(16, dns_txt(["authSource=admin", "&replicaSet=rs0"]))] if name == "cluster0.example.net" && type == 16
  if name == "big.example.net"
    many = ["".b]
    many.clear
    30.times { |i| many << dns_record(33, dns_srv("a-rather-long-shard-name-" + i.to_s + ".example.net", 27017, 0, 0)) }
    return many
  end
  return [dns_record(5, dns_name("real.example.net")), dns_record(16, dns_txt(["replicaSet=rs1"]), dns_name("real.example.net"))] if name == "alias.example.net"
  return [dns_record(16, dns_txt(["x=1"]), [0xc000 | 34].pack("n"))] if name == "loop.example.net"
  return [dns_record(16, "\x40x".b)] if name == "overrun.example.net"
  return [dns_record(33, [1, 2, 3].pack("n3"))] if name == "notarget.example.net"
  return [dns_record(33, [1, 2, 3].pack("n3") + "\x04evil".b) + "\0".b] if name == "shortsrv.example.net"
  return [dns_record(16, dns_txt(["x=1"]), ("\x3f".b + "a" * 63) * 5 + "\0".b)] if name == "longname.example.net"
  if name == "cut.example.net"
    whole = dns_record(16, dns_txt(["replicaSet=rs0"]))
    return [whole.byteslice(0, whole.bytesize - 4)]
  end
  none = ["".b]
  none.clear
  none
end

def dns_reply(query, udp)
  labels = [""]
  labels.clear
  at = 12
  while (size = query.getbyte(at)) != 0
    labels << query.byteslice(at + 1, size)
    at += 1 + size
  end
  name = labels.join(".")
  type = (query.getbyte(at + 1) << 8) | query.getbyte(at + 2)
  code = 0
  code = 2 if name == "broken.example.net"
  code = 3 if name == "missing.example.net"
  code = 5 if name == "refused.example.net"
  answers = dns_answers(name, type)
  question = query.byteslice(12, at + 5 - 12)
  out = query.byteslice(0, 2).b
  out << [0x8180 | code, 1, answers.length, 0, 0].pack("n5") << question
  answers.each { |a| out << a }
  return out unless udp && out.bytesize > 512
  short = query.byteslice(0, 2).b
  short << [0x8380, 1, 0, 0, 0].pack("n5") << question
  short
end

UDP = UDPSocket.new
UDP.bind("127.0.0.1", 0)
PORT = UDP.addr[1]
TCP = TCPServer.new("127.0.0.1", PORT)

Thread.new do
  lost = false
  while true
    query, from = UDP.recvfrom(512)
    next if query.include?("silent")
    if query.include?("lossy") && !lost
      lost = true
      next
    end
    reply = dns_reply(query, true)
    if query.include?("formerr")
      UDP.send(query.byteslice(0, 2) + [0x8181, 0, 0, 0, 0].pack("n5"), 0, from[3], from[1])
      next
    end
    # First junk, and a forged reply with another id, which must be skipped.
    UDP.send("abc", 0, from[3], from[1])
    UDP.send(query.byteslice(0, 2) + [0x8180, 1, 0, 0, 0].pack("n5") + "\xff".b, 0, from[3], from[1])
    forged = reply.dup
    forged.setbyte(0, forged.getbyte(0) ^ 0xff)
    UDP.send(forged, 0, from[3], from[1])
    UDP.send(reply, 0, from[3], from[1])
  end
end

Thread.new do
  while true
    client = TCP.accept
    head = client.read(2)
    reply = dns_reply(client.read((head.getbyte(0) << 8) | head.getbyte(1)), false)
    client.write([reply.bytesize].pack("n") + reply)
    client.close
  end
end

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
NO_TCP = UDPSocket.new
NO_TCP.bind("127.0.0.1", 0)
Thread.new do
  while true
    query, from = NO_TCP.recvfrom(512)
    NO_TCP.send(query.byteslice(0, 2) + [0x8380, 1, 0, 0, 0].pack("n5") + query.byteslice(12, query.bytesize - 12), 0, from[3], from[1])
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
