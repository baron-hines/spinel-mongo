# Twin of test/replica_set_live_test.rb through the mongo gem. It starts
# its own three mongods with --replSet, four to six ports after the
# shared one, and stops them at the end.
require "mongo"
Mongo::Logger.logger.level = Logger::FATAL

base = (ARGV.length > 0 ? ARGV[0].to_i : 27217) + 4
PORTS = [base, base + 1, base + 2]
DIRS = ["a", "b", "c"].map { |n| "build/oracle/replica_set_live/#{n}" }
3.times do |i|
  system("rm -rf #{DIRS[i]} && mkdir -p #{DIRS[i]}/db")
  system("mongod --port #{PORTS[i]} --bind_ip 127.0.0.1 --dbpath #{DIRS[i]}/db --fork " \
         "--logpath #{DIRS[i]}/mongod.log --wiredTigerCacheSizeGB 0.25 --replSet rs0 " \
         "> /dev/null 2>&1") or abort("oracle: mongod --replSet did not start")
end
at_exit { DIRS.each { |d| system("mongod --shutdown --dbpath #{d}/db > /dev/null 2>&1") } }

def member(port)
  "127.0.0.1:#{port}"
end

DIRECT = PORTS.map do |p|
  Mongo::Client.new([member(p)], database: "admin", direct_connection: true, server_selection_timeout: 1)
end

def state(i)
  h = DIRECT[i].database.command(hello: 1).first
  return "primary" if h["isWritablePrimary"] == true
  return "secondary" if h["secondary"] == true
  "other"
rescue Mongo::Error
  "down"
end

def settle(not_primary)
  600.times do
    states = [state(0), state(1), state(2)]
    p = states.index("primary")
    return p if !p.nil? && p != not_primary && states.count("secondary") == 2
    sleep(0.2)
  end
  -1
end

members = (0..2).map { |i| { "_id" => i, "host" => member(PORTS[i]), "priority" => i == 0 ? 2 : 1 } }
DIRECT[0].database.command(replSetInitiate: { "_id" => "rs0", "members" => members })
first = settle(-1)
first = settle(first) while first != 0 && first != -1
puts "initiated: member #{first} is the primary"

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
DIRECT.each(&:close)
