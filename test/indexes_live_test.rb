# Live: the index API against a real mongod. create_one and create_many
# with each option, the indexes listed in one batch and in several (the
# getMores counted by serverStatus), drop_one by name and by keys,
# drop_all, and the failures: a collection that doesn't exist, a unique
# index that refuses a write, one over duplicates, and an index that isn't
# there. Spinel-only, like the other live tests; oracle/indexes_live.rb
# runs the same flow through the mongo gem.
require "mongo"
require_relative "support/live_mongod"

PORT = 27331

def names(coll)
  coll.indexes.to_a.map { |ix| ix["name"] }.sort.join(",")
end

# serverStatus without its storageEngine and wiredTiger sections, which
# hold BSON timestamps.
def get_mores(client)
  status = client.use("admin").database.command(serverStatus: 1, storageEngine: 0, wiredTiger: 0).first
  status["metrics"]["commands"]["getMore"]["total"]
end

def show(ix)
  line = "  " + ix["name"] + ":"
  ix["key"].each { |k, v| line = line + " " + k + "=" + v.to_s }
  ["unique", "sparse", "background", "expireAfterSeconds"].each do |o|
    line = line + " " + o + "=" + ix[o].to_s if ix.key?(o)
  end
  puts line
end

def failure(label, e)
  puts label + ": " + e.class.to_s + " code=" + e.code.to_s + " " + e.code_name.to_s
end

live_mongod_start("indexes", PORT)
client = Mongo::Client.new(["127.0.0.1:" + PORT.to_s], database: "indexes_live")
coll = client[:shipments]
coll.drop

begin
  coll.indexes.to_a
  puts "a missing collection: no error"
rescue Mongo::Error::OperationFailure => e
  failure("a missing collection", e)
end

r = coll.indexes.create_one({ number: 1 }, { background: false, unique: true })
puts "create_one " + r.class.to_s + " " + r.first["numIndexesBefore"].to_s + " to " + r.first["numIndexesAfter"].to_s
r = coll.indexes.create_one({ number: 1 }, { background: false, unique: true })
puts "again " + r.first["numIndexesBefore"].to_s + " to " + r.first["numIndexesAfter"].to_s
r = coll.indexes.create_many([
  { key: { name: 1, rate: -1 }, background: false, name: "by_name_and_rate", sparse: true },
  { key: { departs_at: 1 }, expire_after: 3600 },
  { key: { train_id: 1 }, background: true }
])
puts "create_many " + r.first["numIndexesBefore"].to_s + " to " + r.first["numIndexesAfter"].to_s
puts "each"
coll.indexes.each { |ix| show(ix) }

before = get_mores(client)
puts "batch_size 2: " + coll.indexes(batch_size: 2).to_a.length.to_s + " indexes, getMores " +
     (get_mores(client) - before).to_s

coll.insert_one({ "number" => 1 })
begin
  coll.insert_one({ "number" => 1 })
  puts "a duplicate number: no error"
rescue Mongo::Error::OperationFailure => e
  failure("a duplicate number", e)
end
begin
  coll.indexes.create_one({ number: 1 }, { name: "other", unique: true })
  puts "the same keys, another name: no error"
rescue Mongo::Error::OperationFailure => e
  failure("the same keys, another name", e)
end

puts "drop_one by name " + coll.indexes.drop_one("by_name_and_rate").first["nIndexesWas"].to_s + ", left " + names(coll)
puts "drop_one by keys " + coll.indexes.drop_one({ "departs_at" => 1 }).first["nIndexesWas"].to_s + ", left " + names(coll)
begin
  coll.indexes.drop_one("nope")
  puts "drop_one of none: no error"
rescue Mongo::Error::OperationFailure => e
  failure("drop_one of none", e)
end
begin
  coll.indexes.drop_one("*")
  puts "drop_one *: no error"
rescue Mongo::Error::MultiIndexDrop => e
  puts "drop_one *: " + e.class.to_s + " " + e.message
end
puts "drop_all " + coll.indexes.drop_all.ok?.to_s + ", left " + names(coll)

coll.insert_many([{ "name" => "coal" }, { "name" => "coal" }])
begin
  coll.indexes.create_one({ name: 1 }, { unique: true })
  puts "unique over duplicates: no error"
rescue Mongo::Error::OperationFailure => e
  failure("unique over duplicates", e)
end
puts "left " + names(coll)
coll.drop
client.close
live_mongod_stop("indexes")
