# A DNS server with fixed answers, over UDP and TCP on one free port of
# 127.0.0.1, which it prints. CRuby only.
require "socket"

SRV = 33
TXT = 16
CNAME = 5
HOST = "cluster0.example.net"
SERVICE = "_mongodb._tcp."
QNAME = [0xc00c].pack("n") # a pointer to the question's name

def name(text) = text.split(".").map { |l| [l.bytesize].pack("C") + l }.join + "\0"
def srv(host, port, priority = 0, weight = 0) = [priority, weight, port].pack("n3") + name(host)
def txt(*strings) = strings.map { |s| [s.bytesize].pack("C") + s }.join
def record(type, data, owner = QNAME) = owner + [type, 1, 60, data.bytesize].pack("nnNn") + data

shards = (0..2).map { |i| record(SRV, srv("shard-0#{i}.example.net", 27017 + i, i, 5)) }
# The same with each target's domain a pointer into the question, as real
# servers send it: "example" starts after _mongodb._tcp.cluster0.
domain = 12 + SERVICE.bytesize + "cluster0.".bytesize
packed = (0..2).map do |i|
  label = "shard-0#{i}"
  record(SRV, [0, 0, 27017].pack("n3") + [label.bytesize].pack("C") + label + [0xc000 | domain].pack("n"))
end
many = (0..39).map { |i| record(SRV, srv("a-long-shard-name-%02d.example.net" % i, 27017)) }

ANSWERS = {
  [SERVICE + HOST, SRV] => packed,
  [HOST, TXT] => [record(TXT, txt("authSource=admin&replicaSet=atlas-abc-shard-0"))],
  [SERVICE + "plain.example.net", SRV] => shards,
  [SERVICE + "big.example.net", SRV] => many,
  ["split.example.net", TXT] => [record(TXT, txt("authSource=admin", "&replicaSet=rs0"))],
  ["two.example.net", TXT] => [record(TXT, txt("authSource=admin")), record(TXT, txt("replicaSet=rs0"))],
  ["empty.example.net", TXT] => [record(TXT, txt(""))],
  ["alias.example.net", TXT] => [record(CNAME, name("real.example.net")),
                                 record(TXT, txt("replicaSet=rs1"), name("real.example.net"))],
  # Damaged replies: a name that points at itself, a record longer than the
  # message, and a string longer than its record.
  ["loop.example.net", TXT] => [record(TXT, txt("replicaSet=rs0"), [0xc000 | (12 + 18 + 4)].pack("n"))],
  ["cut.example.net", TXT] => [record(TXT, txt("replicaSet=rs0"))[0..-5]],
  ["overrun.example.net", TXT] => [record(TXT, "\x40replicaSet=rs0")]
}.freeze

def reply(query, udp)
  id, = query.unpack("n")
  labels = []
  at = 12
  while (size = query.getbyte(at)) != 0
    labels << query.byteslice(at + 1, size)
    at += 1 + size
  end
  asked = labels.join(".").downcase
  type = query.byteslice(at + 1, 2).unpack1("n")
  question = query.byteslice(12, at + 5 - 12)
  return nil if asked == "silent.example.net"
  code = { "refused.example.net" => 5, "broken.example.net" => 2, "missing.example.net" => 3 }.fetch(asked, 0)
  records = ANSWERS.fetch([asked, type], [])
  body = [id, 0x8180 | code, 1, records.length, 0, 0].pack("n6") + question + records.join
  return body unless udp && body.bytesize > 512
  [id, 0x8380, 1, 0, 0, 0].pack("n6") + question
end

udp = UDPSocket.new
udp.bind("127.0.0.1", 0)
port = udp.addr[1]
tcp = TCPServer.new("127.0.0.1", port)
$stdout.puts port
$stdout.flush

Thread.new do
  loop do
    client = tcp.accept
    size = client.read(2).unpack1("n")
    body = reply(client.read(size), false)
    client.write([body.bytesize].pack("n") + body) if body
    client.close
  end
end

loop do
  query, from = udp.recvfrom(512)
  body = reply(query, true)
  next unless body
  # First a forged reply with another id, which a resolver must skip.
  forged = body.dup
  forged.setbyte(0, forged.getbyte(0) ^ 0xff)
  udp.send(forged, 0, from[3], from[1])
  udp.send(body, 0, from[3], from[1])
end
