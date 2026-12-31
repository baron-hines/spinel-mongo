# A DNS server in this process, for the tests of Mongo::Srv: it answers
# questions about example.net on PORT, over UDP and TCP, with forged,
# damaged, lost and refused replies among them.
require "socket"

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

# A socket bound to port, beside any others that are.
def dns_socket(port)
  socket = UDPSocket.new
  socket.setsockopt(Socket::SOL_SOCKET, Socket::SO_REUSEADDR, 1)
  socket.bind("127.0.0.1", port)
  socket
end

UDP = dns_socket(0)
PORT = UDP.addr[1]
TCP = TCPServer.new("127.0.0.1", PORT)

# One datagram from port to the client that asked. A socket of its own,
# connected to the client, can write it. send with an address would need
# no such thing, but srv_app_send_test defines a send, and then Spinel
# can't call a socket's.
def dns_send(port, bytes, from)
  socket = dns_socket(port)
  socket.connect(from[3], from[1])
  socket.write(bytes)
  socket.close
end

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
      dns_send(PORT, query.byteslice(0, 2) + [0x8181, 0, 0, 0, 0].pack("n5"), from)
      next
    end
    # First junk, and a forged reply with another id, which must be skipped.
    dns_send(PORT, "abc", from)
    dns_send(PORT, query.byteslice(0, 2) + [0x8180, 1, 0, 0, 0].pack("n5") + "\xff".b, from)
    forged = reply.dup
    forged.setbyte(0, forged.getbyte(0) ^ 0xff)
    dns_send(PORT, forged, from)
    dns_send(PORT, reply, from)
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
