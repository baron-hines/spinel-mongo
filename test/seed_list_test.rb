# Dual-runtime: server selection from a seed list, against pretend
# mongods (test/support/fake_mongod.rb) made into a replica set. A seed
# that is a secondary leads to the primary its hello names, a refused
# seed is skipped, a step-down is followed by the next command (which
# is sent again, since the old primary ran nothing), and the cases with
# no usable server raise NoServerAvailable. CRuby's output is the
# expectation.
require "mongo/client"
require_relative "support/fake_mongod"

class ClusterHub
  def initialize
    @cluster = FakeCluster.new
  end

  def cluster
    @cluster
  end

  def cluster=(c)
    @cluster = c
  end
end

HUB = ClusterHub.new

module Mongo
  class Client
    def default_connector
      HUB.cluster
    end
  end
end

def fake
  FakeMongod.new(16 * 1024 * 1024, 48_000_000, 100_000)
end

HOSTS = ["a:1", "b:2", "c:3"]

def show(name, m)
  puts "  " + name + " opened " + m.opens.length.to_s + ", ran " + m.log.join("; ")
  m.opens.clear
  m.log.clear
end

def failure(label, e)
  puts label + ": " + e.class.to_s + " " + e.message
end

a = fake
b = fake
c = fake
a.member("rs0", false, "b:2", HOSTS)
b.member("rs0", true, "b:2", HOSTS)
c.member("rs0", false, "b:2", HOSTS)
cluster = FakeCluster.new
cluster.add("a:1", a)
cluster.add("b:2", b)
cluster.add("c:3", c)
HUB.cluster = cluster

puts "-- a secondary's address finds the primary"
client = Mongo::Client.new(["a:1"], database: "railyard")
coll = client[:locomotives]
r = coll.insert_one({ "_id" => 1, "name" => "Big Boy" })
puts "insert n=" + r.n.to_s + " count " + coll.count_documents.to_s
show("a", a)
show("b", b)
show("c", c)

puts "-- a step-down"
b.member("rs0", false, "c:3", HOSTS)
c.member("rs0", true, "c:3", HOSTS)
a.member("rs0", false, "c:3", HOSTS)
r = coll.insert_one({ "_id" => 2, "name" => "Mallard" })
puts "insert n=" + r.n.to_s + " count " + coll.count_documents.to_s
show("a", a)
show("b", b)
show("c", c)

puts "-- a refused seed is skipped"
d = Mongo::Client.new(["x:9", "c:3"], database: "railyard")
puts "count " + d[:locomotives].count_documents.to_s
show("c", c)

puts "-- the URI's seed list"
d = Mongo::Client.new("mongodb://a:1,b:2/railyard?replicaSet=rs0")
puts "count " + d[:locomotives].count_documents.to_s
show("a", a)
show("b", b)
show("c", c)

puts "-- direct to a secondary"
d = Mongo::Client.new(["a:1"], database: "railyard", direct_connection: true)
begin
  d[:locomotives].insert_one({ "_id" => 3 })
  puts "no error"
rescue Mongo::Error::OperationFailure => e
  failure("insert", e)
end
show("a", a)

puts "-- no usable server"
[["another set", ["a:1"], { replica_set: "rs1" }], ["no seed answers", ["x:9", "y:8"], {}]].each do |t|
  begin
    Mongo::Client.new(t[1], t[2]).database.command(ping: 1)
    puts t[0] + ": no error"
  rescue Mongo::Error::NoServerAvailable => e
    failure(t[0], e)
  end
end
a.member("rs0", false, "", HOSTS)
b.member("rs0", false, "", HOSTS)
c.member("rs0", false, "", HOSTS)
begin
  Mongo::Client.new(["a:1"]).database.command(ping: 1)
  puts "no primary: no error"
rescue Mongo::Error::NoServerAvailable => e
  failure("no primary", e)
end
begin
  Mongo::Client.new(["x:9"]).database.command(ping: 1)
  puts "one seed refused: no error"
rescue Mongo::Error::NoServerAvailable => e
  failure("one seed refused", e)
end
s = fake
cluster.add("s:4", s)
begin
  Mongo::Client.new(["s:4"], replica_set: "rs0").database.command(ping: 1)
  puts "a standalone, replica_set given: no error"
rescue Mongo::Error::NoServerAvailable => e
  failure("a standalone, replica_set given", e)
end
puts "a standalone: ok=" + Mongo::Client.new(["s:4"]).database.command(ping: 1).ok?.to_s
