# Connection strings the URI test shares with its oracle twin, which
# reads them with the mongo gem's Mongo::URI instead, and how both print
# what they read. Each prints the servers, credentials, database and the
# options this driver uses, or the InvalidURI message line by line.

def uri_cases
  [
    "mongodb://localhost",
    "mongodb://localhost:27018/railyard",
    "mongodb://flatbed:s3cret@db.example:27017/railyard?authSource=admin&authMechanism=SCRAM-SHA-256&appName=depot",
    "mongodb://us%40er:p%3Ass%2Fw%25rd@h/db",
    "mongodb://u:p%41ss%25@h",
    "mongodb://u:@h",
    "mongodb://u@h/?authMechanism=scram-sha-1",
    "mongodb://h/?authMechanism=PLAIN",
    "mongodb://h/?authMechanism=FOO",
    "mongodb://h/?connectTimeoutMS=2500&socketTimeoutMS=1500&directConnection=true",
    "mongodb://h/?connectTimeoutMS=abc&socketTimeoutMS=-5&directConnection=yes",
    "mongodb://h/?connectTimeoutMS=12.5&socketTimeoutMS=0",
    "mongodb://h/?CONNECTTIMEOUTMS=100&appname=lower&AuthSource=ext",
    "mongodb://h/?retryWrites=true&w=majority&replicaSet=rs0&readPreference=primary&foo=bar",
    "mongodb://h/?tls=true",
    "mongodb://h/?ssl=false&tls=false",
    "mongodb://h/?tls=true&ssl=false",
    "mongodb://h/?tls=yes",
    "mongodb://h/?tls=true&tlsCAFile=%2Fetc%2Fssl%2Fca.pem&tlsAllowInvalidHostnames=true",
    "mongodb://h/?ssl=true&tlsAllowInvalidCertificates=false",
    "mongodb://h/?tls=true&tlsInsecure=true",
    "mongodb://h/?tls=true&tlsAllowInvalidHostnames=yes",
    "mongodb://a:1,b:2,c:3/railyard?replicaSet=rs0",
    "mongodb://[::1]:27019/db",
    "mongodb://[::1]",
    "mongodb://[fe80::1]/",
    "mongodb://a:1,b:2/db",
    "mongodb://a:1,b:2/?directConnection=true",
    "mongodb://h/db?appName=first&appName=second",
    "mongodb://h?appName=noslash",
    "mongodb://h/data%20base",
    "mongodb://h/?&&appName=gaps&",
    "mongodb://h/?app%4Eame=enc%20oded",
    "mongodb://%2Ftmp%2Fmongodb-27017.sock/db",
    "mongodb://h:",
    "mongodb://h,",
    "",
    "http://h",
    "mongodb://",
    "mongodb://h/a/b",
    "mongodb://h/?a=1?b=2",
    "mongodb://u:p@",
    "mongodb://a@b@h",
    "mongodb://h:0",
    "mongodb://h:70000",
    "mongodb://user:secret@h:abc",
    "mongodb://.h",
    "mongodb://h.",
    "mongodb://a..b",
    "mongodb://:27017",
    "mongodb://h:1:2",
    "mongodb://,h",
    "mongodb://h/?appName",
    "mongodb://u:p:q@h",
    "mongodb://h/d:b",
    "mongodb://u/ser:p@h"
  ]
end

# mongodb+srv strings, read against srv_answers and txt_answers.
def srv_uri_cases
  [
    "mongodb+srv://cluster0.example.net",
    "mongodb+srv://flatbed:s3cret@cluster0.example.net/railyard?appName=depot",
    "mongodb+srv://cluster0.example.net/?authSource=other&replicaSet=mine",
    "mongodb+srv://cluster0.example.net/?tls=false",
    "mongodb+srv://cluster0.example.net/?ssl=true&tls=false",
    "mongodb+srv://notxt.example.net/db",
    "mongodb+srv://upper.example.net",
    "mongodb+srv://Cluster0.Example.net",
    "mongodb+srv://example.net",
    "mongodb+srv://localhost",
    "mongodb+srv://a.cluster0.example.net",
    "mongodb+srv://sibling.example.net",
    "mongodb+srv://evil.example.net",
    "mongodb+srv://parent.example.net",
    "mongodb+srv://suffix.example.net",
    "mongodb+srv://none.example.net",
    "mongodb+srv://badport.example.net",
    "mongodb+srv://twotxt.example.net",
    "mongodb+srv://badtxt.example.net",
    "mongodb+srv://novalue.example.net",
    "mongodb+srv://emptyvalue.example.net",
    "mongodb+srv://emptytxt.example.net",
    "mongodb+srv://gaptxt.example.net",
    "mongodb+srv://casetxt.example.net",
    "mongodb+srv://balanced.example.net",
    "mongodb+srv://notxt.example.net/?directConnection=true",
    "mongodb+srv://cluster0.example.net/?directConnection=true",
    "mongodb+srv://notxt.example.net/?srvServiceName=other",
    "mongodb+srv://notxt.example.net/?srvMaxHosts=0",
    "mongodb+srv://notxt.example.net/?srvMaxHosts=5",
    "mongodb+srv://notxt.example.net/?srvMaxHosts=1&replicaSet=rs0",
    "mongodb+srv://notxt.example.net/?srvMaxHosts=x",
    "mongodb+srv://cluster0.example.net:27017",
    "mongodb+srv://a.example.net,b.example.net",
    "mongodb+srv://u:p@",
    "mongodb+srv://",
    "mongodb+srv://.example.net",
    "mongodb+srv://u:p@h@cluster0.example.net",
    "mongodb://h/?srvMaxHosts=1",
    "mongodb://h/?srvServiceName=mongodb"
  ]
end

# The SRV records each name has, as [target, port].
def srv_answers(name)
  return [["shard-00.example.net", 27017], ["shard-01.example.net", 27018]] if name == "_mongodb._tcp.cluster0.example.net"
  return [["shard-00.example.net", 27017], ["shard-01.example.net", 27018]] if name == "_mongodb._tcp.Cluster0.Example.net"
  return [["shard-00.example.net", 27017], ["shard-01.example.net", 27018]] if name == "_mongodb._tcp.notxt.example.net"
  return [["other-00.example.net", 27020]] if name == "_other._tcp.notxt.example.net"
  return [["SHARD-00.Example.NET", 27017]] if name == "_mongodb._tcp.upper.example.net"
  return [["shard-00.example.net", 27017]] if name == "_mongodb._tcp.example.net"
  return [["shard-00.localhost", 27017]] if name == "_mongodb._tcp.localhost"
  return [["shard-00.cluster0.example.net", 27017]] if name == "_mongodb._tcp.a.cluster0.example.net"
  return [["shard-00.deep.sibling.example.net", 27017]] if name == "_mongodb._tcp.sibling.example.net"
  return [["shard-00.example.net", 27017], ["shard-00.example.com", 27017]] if name == "_mongodb._tcp.evil.example.net"
  return [["example.net", 27017]] if name == "_mongodb._tcp.parent.example.net"
  return [["shard-00.notexample.net", 27017]] if name == "_mongodb._tcp.suffix.example.net"
  return [["shard-00.example.net", 0]] if name == "_mongodb._tcp.badport.example.net"
  return [["shard-00.example.net", 27017]] if txt_answers(name.sub("_mongodb._tcp.", "")).length > 0
  []
end

def txt_answers(name)
  return ["authSource=admin&replicaSet=atlas-abc-shard-0"] if name == "cluster0.example.net"
  return ["authSource=admin", "replicaSet=rs0"] if name == "twotxt.example.net"
  return ["authSource=admin&ssl=false"] if name == "badtxt.example.net"
  return ["authSource"] if name == "novalue.example.net"
  return ["authSource=&replicaSet=rs0"] if name == "emptyvalue.example.net"
  return [""] if name == "emptytxt.example.net"
  return ["authSource=admin&&replicaSet=rs0"] if name == "gaptxt.example.net"
  return ["AUTHSOURCE=admin&ReplicaSet=a=b"] if name == "casetxt.example.net"
  return ["loadBalanced=true"] if name == "balanced.example.net"
  []
end

def uri_value(v)
  return "nil" if v.nil?
  return "'" + v + "'" if v.is_a?(String)
  return ":" + v.to_s if v.is_a?(Symbol)
  v.to_s
end

def uri_print(servers, user, password, database, options)
  puts "  servers=" + servers.join(",") + " user=" + uri_value(user) + " password=" + uri_value(password) +
       " database=" + database
  line = ""
  [:auth_source, :auth_mech, :app_name, :connect_timeout, :socket_timeout, :direct_connection, :replica_set, :ssl,
   :ssl_ca_cert, :ssl_verify, :ssl_verify_certificate, :ssl_verify_hostname].each do |k|
    line += " " + k.to_s + "=" + uri_value(options[k]) if options.key?(k)
  end
  puts "  options" + line
end

# What a client gets from a mongodb+srv string: the TXT record's options
# and TLS as well as the string's own.
def srv_uri_print_client(options)
  line = ""
  [:auth_source, :replica_set, :ssl, :user].each do |k|
    line += " " + k.to_s + "=" + uri_value(options[k]) if options.key?(k)
  end
  puts "  client" + line
end

def uri_print_error(e)
  puts "  " + e.class.to_s
  e.message.split("\n").each { |l| puts "  | " + l }
end
