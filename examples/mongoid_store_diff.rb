# Runs mongoid_store.rb's steps, then compares each with Mongoid's: the
# commands Mongoid sent for the step, recorded in test/mongoid/census.txt,
# run in a database of their own. A step must read what they read, leave
# the documents they leave, with the same BSON types, and send the same
# commands on shipments, as the server logged them for both. Exits 1 if any
# step differs, or if the census has a step on shipments that is neither
# run nor listed in NOT_RUN.
#
#   spinel $(spin flags) -I . examples/mongoid_store_diff.rb -o build/mongoid_store_diff
#   MONGODB_URI=mongodb://127.0.0.1:27017/examples build/mongoid_store_diff
#
# Run it from the repo root, as it reads the census.
require_relative "mongoid_store"

# The steps on shipments the example doesn't run, by their full names, and
# why. A name that is here and isn't such a step fails the run too.
NOT_RUN = {
  "create_indexes_shipment" => "indexes aren't documents",
  "create_invalid" => "validation, which sends nothing",
  "create_no_train" => "validation, which sends nothing",
  "update_invalid" => "validation, which sends nothing",
  "all_batches" => "Store.each takes no batch size",
  "exists" => "Store.each takes no projection",
  "exists_filtered" => "Store.each takes no projection",
  "exists_id" => "Store.each takes no projection",
  "exists_none" => "Store.each takes no projection",
  "pluck" => "Store.each takes no projection",
  "pluck_two" => "Store.each takes no projection",
  "pluck_missing" => "Store.each takes no projection",
  "delete_all_filtered" => "Store.delete takes an id, not a filter",
  "embedded_build_save_parent" => "embedded documents built first and saved later",
  "embedded_build_two_save_parent" => "embedded documents built first and saved later",
  "embedded_build_save_child" => "embedded documents built first and saved later",
  "embedded_update_child" => "embedded documents changed or removed",
  "embedded_blank_child_field" => "embedded documents changed or removed",
  "embedded_change_save_parent" => "embedded documents changed or removed",
  "embedded_change_two_save_parent" => "embedded documents changed or removed",
  "embedded_change_parent_and_child" => "embedded documents changed or removed",
  "embedded_change_and_add" => "embedded documents changed or removed",
  "embedded_destroy_child" => "embedded documents changed or removed",
  "embedded_delete" => "embedded documents changed or removed",
  "embedded_find_and_where" => "embedded documents searched in memory, which sends nothing",
  "embedded_destroy_all_filtered" => "embedded documents changed or removed",
  "embedded_delete_all_filtered" => "embedded documents changed or removed",
  "embedded_replace" => "embedded documents changed or removed",
  "nested_add" => "nested attributes",
  "nested_change" => "nested attributes",
  "nested_remove" => "nested attributes",
  "nested_remove_two" => "nested attributes",
  "nested_add_change_remove" => "nested attributes",
  "nested_create_parent" => "nested attributes",
  "embedded_clear" => "embedded documents changed or removed",
  "has_one_load" => "relations between models",
  "has_one_assign" => "relations between models",
  "nested_referenced_add" => "nested attributes",
  "nested_referenced_change_remove" => "nested attributes",
  "includes_belongs_to" => "relations between models",
  "includes_has_many" => "relations between models",
  "includes_filtered" => "relations between models",
  "dependent_restrict_error_train" => "relations between models",
  "dependent_restrict_error_none" => "relations between models",
  "dependent_destroy_setup" => "relations between models",
  "dependent_destroy" => "relations between models",
  "dependent_destroy_none" => "relations between models",
  "dependent_delete_all_setup" => "relations between models",
  "dependent_delete_all" => "relations between models",
  "dependent_delete_all_none" => "relations between models",
  "dependent_nullify_setup" => "relations between models",
  "dependent_nullify" => "relations between models",
  "dependent_nullify_none" => "relations between models",
  "dependent_restrict_exception" => "relations between models",
  "dependent_restrict_exception_none" => "relations between models",
  "dependent_has_one" => "relations between models"
}.freeze

def decode(hex)
  bytes = [hex].pack("H*")
  # The gem has no BSON.decode, and this driver no ByteBuffer.
  defined?(BSON::ByteBuffer) ? BSON::Document.from_bson(BSON::ByteBuffer.new(bytes)) : BSON.decode(bytes)
end

# What a reply says, written as the example writes what it read.
def read_text(shown, command, reply)
  return shown.list(reply["values"]) if command == "distinct"
  return "" unless command == "find" || command == "aggregate"
  batch = reply["cursor"]["firstBatch"]
  return shown.documents(batch) if command == "find"
  batch.length == 0 ? "0" : batch[0]["n"].to_s
end

# The census's clock: a minute later at each step, from this.
clock = Shown.millis(Time.utc(2026, 1, 2, 3, 4, 5, 678_000))
times = StepTimes.new
names = []
commands = []
documents = []
on_shipments = []
File.read("test/mongoid/census.txt").split("\n").each do |line|
  name, command, hex = line.split(" ")
  name = name.to_s
  unless names.include?(name)
    clock += 60_000
    times.add(name, clock, clock)
  end
  names.push(name)
  commands.push(command.to_s)
  document = command == "-" ? BSON::Document.new : decode(hex.to_s)
  documents.push(document)
  on = command == "-" || document[command.to_s] == Shipment::COLLECTION
  on_shipments.push(name) if on && !on_shipments.include?(name)
end

mongoid = Mongoid::Store.client.use("examples_mongoid")
Shown.clear(mongoid)
differ = 0
puts ""
STEPS.each do |step|
  seen = Shown.start(mongoid)
  read = ""
  names.each_with_index do |name, i|
    next if name != step.name || commands[i] == "-"
    reply = mongoid.database.command(documents[i]).first
    # A find of the train a shipment belongs to isn't the example's.
    read = read_text(Shown.new(times), commands[i], reply) if documents[i][commands[i]] == Shipment::COLLECTION
  end
  read = "" if step.name == "destroy_all_filtered" # it reads only to destroy
  Shown.stop(mongoid)
  sent = Shown.new(times).commands(mongoid, seen)
  left = Shown.new(times).collection(mongoid)
  if on_shipments.include?(step.name) && read == step.read && sent == step.sent && left == step.left
    puts "same " + step.name
  else
    differ += 1
    puts "DIFFERENT " + step.name + (on_shipments.include?(step.name) ? "" : ", which isn't in the census")
    puts "Mongoid sent:\n" + sent + "\nread:\n" + read + "\nand left:\n" + left
    puts "The example sent:\n" + step.sent + "\nread:\n" + step.read + "\nand left:\n" + step.left
  end
end
Shown.clear(mongoid)
Mongoid::Store.client.close

run = []
STEPS.each { |step| run.push(step.name) }
skipped = 0
on_shipments.each do |name|
  next if run.include?(name)
  skipped += 1
  why = NOT_RUN.fetch(name, "")
  differ += 1 if why == ""
  puts "not run: " + name + ", " + (why == "" ? "for NO REASON GIVEN" : why)
end
NOT_RUN.each do |name, _why|
  next if on_shipments.include?(name) && !run.include?(name)
  differ += 1
  puts "listed as not run, but isn't a skipped step: " + name
end
puts "ran " + run.length.to_s + " of the census's " + on_shipments.length.to_s + " steps on shipments, " + skipped.to_s + " not run"
puts differ == 0 ? "every step run sends, reads and leaves what Mongoid does" : differ.to_s + " problems"
exit(1) if differ > 0
