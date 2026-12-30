# Runs mongoid_store.rb's steps, then compares each with Mongoid's: the
# commands Mongoid sent for the step, recorded in test/mongoid/census.txt,
# run in a database of their own, and the documents they leave must be the
# documents the example left after that step. For a step that reads, what
# the two read must be the same as well. Exits 1 if any step differs.
#
#   spinel $(spin flags) -I . examples/mongoid_store_diff.rb -o build/mongoid_store_diff
#   MONGODB_URI=mongodb://127.0.0.1:27017/examples build/mongoid_store_diff
#
# Run it from the repo root, as it reads the census.
require_relative "mongoid_store"

def decode(hex)
  bytes = [hex].pack("H*")
  # The gem has no BSON.decode, and this driver no ByteBuffer.
  defined?(BSON::ByteBuffer) ? BSON::Document.from_bson(BSON::ByteBuffer.new(bytes)) : BSON.decode(bytes)
end

# What a reply says, written as the example writes what it read.
def read_text(command, reply)
  return Shown.new.list(reply["values"]) if command == "distinct"
  return "" unless command == "find" || command == "aggregate"
  batch = reply["cursor"]["firstBatch"]
  return Shown.documents(batch) if command == "find"
  batch.length == 0 ? "0" : batch[0]["n"].to_s
end

names = []
commands = []
hexes = []
File.read("test/mongoid/census.txt").split("\n").each do |line|
  step, command, hex = line.split(" ")
  names.push(step.to_s)
  commands.push(command.to_s)
  hexes.push(hex.to_s)
end

mongoid = Mongoid::Store.client.use("examples_mongoid")
mongoid[Shipment::COLLECTION].drop
differ = 0
puts ""
STEPS.each do |step|
  recorded = false
  read = ""
  names.each_with_index do |name, i|
    next if name != step.name
    recorded = true
    next if commands[i] == "-"
    reply = mongoid.database.command(decode(hexes[i])).first
    read = read_text(commands[i], reply)
  end
  left = Shown.collection(mongoid)
  if recorded && read == step.read && left == step.left
    puts "same " + step.name
  else
    differ += 1
    puts "DIFFERENT " + step.name + (recorded ? "" : ", which isn't in the census")
    puts "Mongoid read:\n" + read + "\nand left:\n" + left
    puts "The example read:\n" + step.read + "\nand left:\n" + step.left
  end
end
puts (STEPS.length - differ).to_s + "/" + STEPS.length.to_s + " steps leave Mongoid's documents"

mongoid[Shipment::COLLECTION].drop
Mongoid::Store.collection(Shipment::COLLECTION).drop
Mongoid::Store.client.close
exit(1) if differ > 0
