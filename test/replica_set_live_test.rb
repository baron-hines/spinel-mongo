# Live: a seed list against a three-member replica set on private ports,
# initiated here with the first member at priority 2, so it is the first
# primary. A client given only the third member's address finds the
# primary and sends every command there. After the primary steps down,
# the next write, sent first to the old primary, is refused as not
# primary and sent again to the new one. Spinel-only (the committed
# .expected keeps spin test from running it under CRuby);
# oracle/replica_set_live.rb runs the same flow through the mongo gem,
# which retries the write as a retryable write.
require "mongo"
require_relative "support/live_mongod"

PORTS = [27327, 27328, 27329]
NAMES = ["rs-a", "rs-b", "rs-c"]

def member(port)
  "127.0.0.1:" + port.to_s
end

i = 0
while i < 3
  live_mongod_start(NAMES[i], PORTS[i], "--replSet rs0")
  i += 1
end

DIRECT = []
PORTS.each { |p| DIRECT.push(Mongo::Client.new([member(p)], database: "admin", direct_connection: true)) }

def state(i)
  h = DIRECT[i].database.command(hello: 1).first
  return "primary" if h["isWritablePrimary"] == true
  return "secondary" if h["secondary"] == true
  "other"
rescue Mongo::Error
  "down"
end

# Waits until a member other than not_primary is the primary and the
# other two are secondaries; the primary's index, or -1.
def settle(not_primary)
  tries = 0
  while tries < 600
    primary = -1
    secondaries = 0
    i = 0
    while i < 3
      s = state(i)
      primary = i if s == "primary"
      secondaries += 1 if s == "secondary"
      i += 1
    end
    return primary if primary >= 0 && primary != not_primary && secondaries == 2
    sleep(0.2)
    tries += 1
  end
  -1
end

members = []
i = 0
while i < 3
  members.push({ "_id" => i, "host" => member(PORTS[i]), "priority" => i == 0 ? 2 : 1 })
  i += 1
end
DIRECT[0].database.command(replSetInitiate: { "_id" => "rs0", "members" => members })
first = settle(-1)
while first != 0 && first != -1
  first = settle(first)
end
puts "initiated: member " + first.to_s + " is the primary"

client = Mongo::Client.new([member(PORTS[2])], database: "rs_live")
coll = client[:locomotives]
coll.drop
coll.insert_one({ "_id" => 1, "name" => "Big Boy" })
puts "through a secondary's address: count " + coll.count_documents.to_s
puts "commands go to the primary: " + client.database.command(hello: 1).first["isWritablePrimary"].to_s

begin
  DIRECT[0].database.command(replSetStepDown: 60)
rescue Mongo::Error
  nil
end
second = settle(0)
puts "stepped down: the primary moved " + (second > 0).to_s

coll.insert_one({ "_id" => 2, "name" => "Mallard" })
puts "a write after the step-down: count " + coll.count_documents.to_s
puts "commands go to the new primary: " + client.database.command(hello: 1).first["isWritablePrimary"].to_s

client.close
DIRECT.each { |c| c.close }
i = 0
while i < 3
  live_mongod_stop(NAMES[i])
  i += 1
end
