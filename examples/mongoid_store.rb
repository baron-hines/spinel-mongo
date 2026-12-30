# The code Roundhouse will generate for a Mongoid model, written by hand:
# Mongoid::Store, the few calls it makes on this driver, and a typed
# Shipment whose encode and decode are the only code that touches a
# BSON::Document. Shipment is the model of test/mongoid/README.md, and the
# steps at the end have the names of the census's. mongoid_store_diff.rb
# compares what they leave with what Mongoid left.
#
#   spinel $(spin flags) -I . examples/mongoid_store.rb -o build/mongoid_store
#   MONGODB_URI=mongodb://127.0.0.1:27017/examples build/mongoid_store
#   MONGODB_URI=mongodb://127.0.0.1:27017/examples ruby examples/mongoid_store.rb
require "bigdecimal"
require "mongo"

module Mongoid
  module Store
    def self.configure(uri)
      @client = Mongo::Client.new(uri)
      nil
    end

    def self.client
      @client
    end

    def self.collection(name)
      @client[name]
    end

    # doc has its _id already.
    def self.insert(name, doc)
      collection(name).insert_one(doc)
      nil
    end

    # No limit, as Mongoid's find and find_by send none.
    def self.find_one(name, filter)
      collection(name).find(filter).first
    end

    # An empty sort, a skip of 0 and a limit of 0 ask for nothing.
    def self.each(name, filter, sort, skip, limit)
      view = collection(name).find(filter)
      view = view.sort(sort) if sort.length > 0
      view = view.skip(skip) if skip > 0
      view = view.limit(limit) if limit > 0
      view.each { |doc| yield doc }
      nil
    end

    # Sends nothing when nothing changed, as Mongoid does.
    def self.update(name, id, set, unset)
      change = BSON::Document.new
      change["$unset"] = unset if unset.length > 0
      change["$set"] = set if set.length > 0
      collection(name).update_one({ "_id" => id }, change) if change.length > 0
      nil
    end

    # New embedded documents, one or { "$each" => several }, with the
    # parent's fields that go in the same update.
    def self.push(name, id, field, added, set)
      change = BSON::Document.new
      change["$push"] = { field => added }
      change["$set"] = set if set.length > 0
      collection(name).update_one({ "_id" => id }, change)
      nil
    end

    def self.delete(name, id)
      collection(name).delete_one({ "_id" => id })
      nil
    end

    def self.count(name, filter)
      collection(name).count_documents(filter)
    end

    def self.distinct(name, field, filter)
      collection(name).distinct(field, filter)
    end
  end
end

class Inspection
  attr_reader :id, :inspector, :passed

  def initialize
    @id = BSON::ObjectId.new
    @inspector = nil
    @passed = nil
    @names = []
  end

  def inspector=(value)
    @names.push("inspector") unless @names.include?("inspector")
    @inspector = value
  end

  def passed=(value)
    @names.push("passed") unless @names.include?("passed")
    @passed = value
  end

  def __to_bson_document
    doc = BSON::Document.new
    doc["_id"] = @id
    @names.each do |name|
      case name
      when "inspector" then doc["inspector"] = @inspector
      when "passed" then doc["passed"] = @passed
      end
    end
    doc
  end

  def self.__from_bson_document(doc)
    inspection = Inspection.new
    inspection.__load(doc)
    inspection
  end

  def __load(doc)
    v = doc["_id"]
    @id = v if v.is_a?(BSON::ObjectId)
    v = doc["inspector"]
    @inspector = v if v.is_a?(String)
    v = doc["passed"]
    @passed = v if v == true || v == false
    @names = doc.keys
    nil
  end
end

class Shipment
  COLLECTION = "shipments"
  # The defaults Mongoid sets after what new was given: a lambda, and a
  # false. One with any other fixed value would come before that.
  DEFAULTS = ["hazardous", "wb"].freeze

  attr_reader :id, :name, :cargo, :weight_tons, :hazardous, :rate, :departs_at, :arrives_at, :packed_on,
              :depot_id, :tags, :manifest, :waybill, :price, :train_id, :inspections, :updated_at, :created_at

  # The block stands for the attributes Mongoid's new and create take. A
  # field assigned later goes after the defaults, as in Mongoid.
  def initialize
    @id = BSON::ObjectId.new
    @name = nil
    @cargo = nil
    @weight_tons = nil
    @hazardous = false
    @rate = nil
    @departs_at = nil
    @arrives_at = nil
    @packed_on = nil
    @depot_id = nil
    @tags = nil
    @manifest = nil
    @waybill = "WB-0"
    @price = nil
    @train_id = nil
    @inspections = []
    @updated_at = nil
    @created_at = nil
    # The stored names of the fields that have a value, nil included, in
    # the order they got one: the order an insert writes them.
    @names = []
    # The stored names assigned since the last save, and those removed.
    @assigned = []
    @removed = []
    # The document as it was last stored, which a save compares with.
    @stored = {}
    @persisted = false
    yield self if block_given?
    __defaults
  end

  # Gives the fields that have no value their defaults, which count as
  # assigned: Mongoid sends them with the next update of a document that
  # was stored without them.
  def __defaults
    DEFAULTS.each { |name| __assigned(name) unless @names.include?(name) }
    nil
  end

  def persisted?
    @persisted
  end

  def __assigned(name)
    @names.push(name) unless @names.include?(name)
    @assigned.push(name) unless @assigned.include?(name)
    @removed.delete(name)
    nil
  end

  def name=(value)
    __assigned("name")
    @name = value
  end

  def cargo=(value)
    __assigned("cargo")
    @cargo = value
  end

  def weight_tons=(value)
    __assigned("weight_tons")
    @weight_tons = value
  end

  def hazardous=(value)
    __assigned("hazardous")
    @hazardous = value
  end

  def rate=(value)
    __assigned("rate")
    @rate = value
  end

  def departs_at=(value)
    __assigned("departs_at")
    @departs_at = value
  end

  def arrives_at=(value)
    __assigned("arrives_at")
    @arrives_at = value
  end

  # A Date field, stored as its midnight in UTC, which is what this holds:
  # Spinel refuses a program with both this driver and Date (README.md,
  # "Spinel notes").
  def packed_on=(value)
    __assigned("packed_on")
    @packed_on = value
  end

  def depot_id=(value)
    __assigned("depot_id")
    @depot_id = value
  end

  def tags=(value)
    __assigned("tags")
    @tags = value
  end

  def manifest=(value)
    __assigned("manifest")
    @manifest = value
  end

  # field :wb, as: :waybill
  def waybill=(value)
    __assigned("wb")
    @waybill = value
  end

  def price=(value)
    __assigned("price")
    @price = value
  end

  def train_id=(value)
    __assigned("train_id")
    @train_id = value
  end

  # For a new Shipment. A stored one's are added with push_inspection.
  def inspections=(value)
    __assigned("inspections")
    @inspections = value
  end

  # --- the codec

  def __to_bson_document
    doc = BSON::Document.new
    doc["_id"] = @id
    @names.each { |name| __write(doc, name) }
    doc
  end

  # One field, under its stored name.
  def __write(doc, name)
    case name
    when "name" then doc[name] = @name
    when "cargo" then doc[name] = @cargo
    when "weight_tons" then doc[name] = @weight_tons
    when "hazardous" then doc[name] = @hazardous
    when "rate" then doc[name] = @rate
    when "departs_at" then doc[name] = @departs_at
    when "arrives_at" then doc[name] = @arrives_at
    when "packed_on" then doc[name] = @packed_on
    when "depot_id" then doc[name] = @depot_id
    when "tags" then doc[name] = @tags
    when "manifest" then doc[name] = @manifest
    when "wb" then doc[name] = @waybill
    when "price" then doc[name] = @price
    when "train_id" then doc[name] = @train_id
    when "inspections" then doc[name] = @inspections.map { |i| i.__to_bson_document }
    when "updated_at" then doc[name] = @updated_at
    when "created_at" then doc[name] = @created_at
    end
    nil
  end

  def self.__from_bson_document(doc)
    shipment = Shipment.new
    shipment.__load(doc)
    shipment
  end

  def __load(doc)
    v = doc["_id"]
    @id = v if v.is_a?(BSON::ObjectId)
    v = doc["name"]
    @name = v.is_a?(String) ? v : nil
    v = doc["cargo"]
    @cargo = v.is_a?(String) ? v : nil
    v = doc["weight_tons"]
    @weight_tons = v.is_a?(Integer) ? v : nil
    v = doc["hazardous"]
    @hazardous = v == true || v == false ? v : nil
    v = doc["rate"]
    @rate = v.is_a?(Float) ? v : nil
    v = doc["departs_at"]
    @departs_at = v.is_a?(Time) ? v : nil
    v = doc["arrives_at"]
    @arrives_at = v.is_a?(Time) ? v : nil
    v = doc["packed_on"]
    @packed_on = v.is_a?(Time) ? v : nil
    v = doc["depot_id"]
    @depot_id = v.is_a?(BSON::ObjectId) ? v : nil
    v = doc["tags"]
    @tags = v.is_a?(Array) ? v : nil
    v = doc["manifest"]
    @manifest = v.is_a?(Hash) ? v : nil
    v = doc["wb"]
    @waybill = v.is_a?(String) ? v : nil
    # The driver reads a Decimal128, the gem a BigDecimal.
    v = doc["price"]
    @price = v.is_a?(BSON::Decimal128) ? v.to_big_decimal : (v.is_a?(BigDecimal) ? v : nil)
    v = doc["train_id"]
    @train_id = v.is_a?(BSON::ObjectId) ? v : nil
    @inspections = []
    v = doc["inspections"]
    v.each { |i| @inspections.push(Inspection.__from_bson_document(i)) if i.is_a?(Hash) } if v.is_a?(Array)
    v = doc["updated_at"]
    @updated_at = v.is_a?(Time) ? v : nil
    v = doc["created_at"]
    @created_at = v.is_a?(Time) ? v : nil
    if !doc.key?("hazardous")
      @hazardous = false
    end
    if !doc.key?("wb")
      @waybill = "WB-0"
    end
    @names = doc.keys
    __stored(doc)
    __defaults
  end

  # --- persistence

  # The record now equals doc.
  def __stored(doc)
    @assigned = []
    @removed = []
    @stored = Shipment.__copy_hash(doc)
    @persisted = true
    nil
  end

  # An Array or a Hash can change in place, so the stored one is a copy.
  def self.__copy(value)
    if value.is_a?(Array)
      list = []
      value.each { |v| list.push(Shipment.__copy(v)) }
      list
    elsif value.is_a?(Hash)
      Shipment.__copy_hash(value)
    else
      value
    end
  end

  def self.__copy_hash(value)
    hash = {}
    value.each { |k, v| hash[k.to_s] = Shipment.__copy(v) }
    hash
  end

  # The timestamps come after every other field.
  def __insert
    now = Time.now.utc
    @updated_at = now
    @created_at = now
    @names.push("updated_at")
    @names.push("created_at")
    doc = __to_bson_document
    Mongoid::Store.insert(COLLECTION, doc)
    __stored(doc)
  end

  # The fields an update sets: those whose value isn't the stored one, in
  # the order they were first assigned. tags and manifest may have changed
  # without being assigned.
  def __changed(doc)
    names = @assigned.dup
    ["tags", "manifest"].each { |name| names.push(name) if @names.include?(name) && !names.include?(name) }
    names.select { |name| !@removed.include?(name) && doc[name] != @stored[name] }
  end

  # A save that changes nothing sends nothing.
  def save
    return __insert unless @persisted
    changed = __changed(__to_bson_document)
    return nil if changed.empty? && @removed.empty?
    unset = BSON::Document.new
    @removed.each { |name| unset[name] = true }
    set = BSON::Document.new
    changed.each { |name| __write(set, name) }
    @updated_at = Time.now.utc
    __write(set, "updated_at")
    @names.push("updated_at") unless @names.include?("updated_at")
    Mongoid::Store.update(COLLECTION, @id, set, unset)
    __stored(__to_bson_document)
  end

  def remove_depot_id
    @depot_id = nil
    @names.delete("depot_id")
    @removed.push("depot_id") unless @removed.include?("depot_id")
    nil
  end

  def push_inspection(inspection)
    Mongoid::Store.push(COLLECTION, @id, "inspections", inspection.__to_bson_document, __touch)
    __pushed(inspection)
  end

  # Several go in one $push, and updated_at in an update of its own.
  def push_inspections(inspections)
    docs = inspections.map { |i| i.__to_bson_document }
    Mongoid::Store.push(COLLECTION, @id, "inspections", { "$each" => docs }, {})
    Mongoid::Store.update(COLLECTION, @id, __touch, {})
    inspections.each { |i| __pushed(i) }
    nil
  end

  def __touch
    @updated_at = Time.now.utc
    set = BSON::Document.new
    __write(set, "updated_at")
    set
  end

  def __pushed(inspection)
    @inspections.push(inspection)
    @names.push("inspections") unless @names.include?("inspections")
    nil
  end

  def destroy
    Mongoid::Store.delete(COLLECTION, @id)
    @persisted = false
    nil
  end

  def reload
    doc = Mongoid::Store.find_one(COLLECTION, { "_id" => @id })
    __load(doc) unless doc.nil?
    nil
  end

  def self.find(id)
    doc = Mongoid::Store.find_one(COLLECTION, { "_id" => id })
    doc.nil? ? nil : __from_bson_document(doc)
  end

  def self.where(filter, sort, skip, limit)
    shipments = []
    Mongoid::Store.each(COLLECTION, filter, sort, skip, limit) { |doc| shipments.push(__from_bson_document(doc)) }
    shipments
  end
end

# --- showing what a step sent and left, the same way for Mongoid's

# When each step ran, in milliseconds, so that a timestamp can be shown
# as the step it was written in.
class StepTimes
  def initialize
    @names = []
    @from = []
    @to = []
  end

  def add(name, from, to)
    @names.push(name)
    @from.push(from)
    @to.push(to)
    nil
  end

  def name(millis)
    i = 0
    while i < @names.length
      return "<" + @names[i] + ">" if millis >= @from[i] && millis <= @to[i]
      i += 1
    end
    "written in no step, at " + millis.to_s
  end
end

# Documents as text, in their field order. An id is named by where it
# first appears, and created_at and updated_at by their step. Every other
# value is shown whole.
class Shown
  # A value nested deeper than this would hide its type (see types).
  DEPTH = 5

  # The parts of a command the server logged that Mongoid or the store
  # chose, without the session's.
  PARTS = ["find", "aggregate", "distinct", "getMore", "key", "query", "filter", "pipeline", "projection", "sort", "skip",
           "limit", "batchSize", "q", "u", "multi", "upsert"].freeze

  def initialize(times)
    @times = times
    @ids = {}
  end

  def self.millis(time)
    time.to_i * 1000 + time.usec / 1000
  end

  def id(id)
    hex = id.to_s
    @ids[hex] = "id" + (@ids.length + 1).to_s unless @ids.key?(hex)
    @ids[hex]
  end

  def document(doc)
    parts = []
    doc.each { |k, v| parts.push(k.to_s + ": " + field(k.to_s, v)) }
    "{" + parts.join(", ") + "}"
  end

  def field(key, value)
    if (key == "created_at" || key == "updated_at") && value.is_a?(Time)
      @times.name(Shown.millis(value))
    else
      value(value)
    end
  end

  def list(values)
    parts = []
    values.each { |v| parts.push(value(v)) }
    "[" + parts.join(", ") + "]"
  end

  def value(v)
    if v.is_a?(Hash)
      document(v)
    elsif v.is_a?(Array)
      list(v)
    elsif v.is_a?(BSON::ObjectId)
      id(v)
    elsif v.is_a?(Time)
      "time " + Shown.millis(v).to_s
    elsif v.is_a?(BigDecimal)
      "decimal " + BSON::Decimal128.new(v.to_s).to_s
    elsif v.is_a?(BSON::Decimal128)
      "decimal " + v.to_s
    elsif v.is_a?(String)
      "\"" + v + "\""
    elsif v.nil?
      "null"
    else
      v.to_s
    end
  end

  def documents(docs)
    lines = []
    docs.each { |doc| lines.push(document(doc)) }
    lines.join("\n")
  end

  # Every document in a client's shipments, then the BSON types of its
  # values, which the server knows: a program sees int32 and int64 alike.
  def collection(client)
    docs = []
    client[Shipment::COLLECTION].find({}).sort({ "_id" => 1 }).each { |doc| docs.push(doc) }
    reply = client.database.command({ "aggregate" => Shipment::COLLECTION, "cursor" => { "batchSize" => 1000 },
                                      "pipeline" => [{ "$sort" => { "_id" => 1 } },
                                                     { "$project" => { "_id" => 0, "types" => Shown.types("$$ROOT", DEPTH) } }] }).first
    types = documents(reply["cursor"]["firstBatch"])
    raise "a value is nested deeper than " + DEPTH.to_s if types.include?("\"object\"") || types.include?("\"array\"")
    documents(docs) + "\n" + types
  end

  # An aggregation expression for the types in value, lists in the place
  # of documents and arrays.
  def self.types(value, depth)
    return { "$type" => value } if depth == 0
    item = "v" + depth.to_s
    fields = { "$map" => { "input" => { "$objectToArray" => value }, "as" => item, "in" => types("$$" + item + ".v", depth - 1) } }
    members = { "$map" => { "input" => value, "as" => item, "in" => types("$$" + item, depth - 1) } }
    { "$switch" => { "branches" => [{ "case" => { "$eq" => [{ "$type" => value }, "object"] }, "then" => fields },
                                    { "case" => { "$eq" => [{ "$type" => value }, "array"] }, "then" => members }],
                     "default" => { "$type" => value } } }
  end

  # The commands on shipments the server has logged, from the one after
  # the first seen of them, with the documents of an insert left out:
  # collection shows them.
  def commands(client, seen)
    lines = []
    Shown.log(client).skip(seen).each do |entry|
      parts = [entry["op"].to_s]
      command = entry["command"]
      PARTS.each { |k| parts.push(k + ": " + value(command[k])) if command.key?(k) }
      lines.push(parts.join(" "))
    end
    lines.join("\n")
  end

  def self.log(client)
    client["system.profile"].find({ "ns" => client.database.name + "." + Shipment::COLLECTION }).sort({ "$natural" => 1 })
  end

  # Has the server log every command until stop, and returns how many on
  # shipments it had logged before.
  def self.start(client)
    seen = 0
    log(client).each { |_entry| seen += 1 }
    client.database.command({ "profile" => 2 })
    seen
  end

  def self.stop(client)
    client.database.command({ "profile" => 0 })
    nil
  end

  def self.clear(client)
    stop(client) # a run that failed left it on, and then it can't be dropped
    client["system.profile"].drop
    client[Shipment::COLLECTION].drop
    nil
  end
end

# --- the steps

# What a step read, the commands it sent, and the collection after it.
class StepResult
  attr_reader :name, :read, :sent, :left

  def initialize(name, read, sent, left)
    @name = name
    @read = read
    @sent = sent
    @left = left
  end
end

STEPS = []
TIMES = StepTimes.new

def step(name)
  client = Mongoid::Store.client
  sleep(0.002) # so that no two steps share a millisecond
  seen = Shown.start(client)
  from = Shown.millis(Time.now)
  read = "#{yield}" # a String of its own: Spinel 7181da6 refuses a bare yield here
  TIMES.add(name, from, Shown.millis(Time.now))
  Shown.stop(client)
  sent = Shown.new(TIMES).commands(client, seen)
  STEPS.push(StepResult.new(name, read, sent, Shown.new(TIMES).collection(client)))
  puts name + (sent == "" ? "" : "\n  " + sent.split("\n").join("\n  ")) + (read == "" ? "" : "\n  => " + read.split("\n").join("\n     "))
end

def shown(shipments)
  docs = []
  shipments.each { |s| docs.push(s.__to_bson_document) }
  Shown.new(TIMES).documents(docs)
end

# What a query finds, as shown.
def where(filter, sort = {}, skip = 0, limit = 0)
  shown(Shipment.where(filter, sort, skip, limit))
end

def found(id)
  shipment = Shipment.find(id)
  shipment.nil? ? "" : shown([shipment])
end

def shipment(name, train_id)
  Shipment.new do |s|
    s.name = name
    s.train_id = train_id
  end
end

def inspection(inspector)
  i = Inspection.new
  i.inspector = inspector
  i
end

def passed(inspector, value)
  i = inspection(inspector)
  i.passed = value
  i
end

Mongoid::Store.configure(ENV.fetch("MONGODB_URI", "mongodb://127.0.0.1:27017/examples"))
Shown.clear(Mongoid::Store.client)
big_boy = BSON::ObjectId.new
mallard = BSON::ObjectId.new
scotsman = BSON::ObjectId.new

coal = Shipment.new do |s|
  s.name = "Coal"
  s.cargo = "anthracite"
  s.weight_tons = 120
  s.hazardous = true
  s.rate = 12.5
  s.departs_at = Time.utc(2026, 2, 3, 4, 5, 6, 789_000)
  s.arrives_at = Time.utc(2026, 2, 4, 5, 6, 7)
  s.packed_on = Time.utc(2026, 2, 1)
  s.depot_id = BSON::ObjectId.new
  s.tags = ["bulk", 7, nil]
  s.manifest = { "wagons" => 12, "crew" => { "lead" => "Ada" } }
  s.waybill = "WB-1"
  s.train_id = big_boy
end
step("create_every_type") do
  coal.save
  ""
end
steel = shipment("Steel", big_boy)
step("create_defaults") do
  steel.save
  ""
end
step("create_explicit_nil") do
  made = Shipment.new do |s|
    s.name = "Grain"
    s.cargo = nil
    s.rate = nil
    s.train_id = mallard
  end
  made.save
  ""
end
step("create_out_of_order") do
  made = Shipment.new do |s|
    s.rate = 1.5
    s.cargo = "oats"
    s.name = "Oats"
    s.train_id = mallard
  end
  made.save
  ""
end
# A form's Strings, as Mongoid's casts leave them.
step("create_from_form") do
  made = Shipment.new do |s|
    s.name = "Hay"
    s.cargo = ""
    s.weight_tons = nil
    s.hazardous = false
    s.rate = nil
    s.train_id = BSON::ObjectId.from_string(mallard.to_s)
  end
  made.save
  ""
end
ore = Shipment.new do |s|
  s.name = "Ore"
  s.weight_tons = 2_147_483_648
  s.train_id = mallard
end
step("create_int64") do
  ore.save
  ""
end
step("create_int32_max") do
  made = Shipment.new do |s|
    s.name = "Sand"
    s.weight_tons = 2_147_483_647
    s.train_id = mallard
  end
  made.save
  ""
end
step("create_by_train_id") do
  made = Shipment.new do |s|
    s.name = "Salt"
    s.weight_tons = 5
    s.train_id = mallard
  end
  made.save
  ""
end

step("update_one_field") do
  coal.cargo = "bituminous"
  coal.save
  ""
end
step("update_blanked") do
  coal.rate = nil
  coal.save
  ""
end
step("update_blanked_string") do
  coal.cargo = ""
  coal.save
  ""
end
step("update_set_and_blank") do
  coal.weight_tons = 130
  coal.cargo = nil
  coal.save
  ""
end
step("update_nothing") do
  coal.weight_tons = 130
  coal.save
  ""
end
step("reload") do
  coal.reload
  shown([coal])
end
step("save_array_and_hash") do
  coal.tags.push("late")
  coal.manifest["wagons"] = 13
  coal.save
  ""
end
step("update_alias") do
  coal.waybill = "WB-2"
  coal.save
  ""
end
step("remove_attribute") do
  coal.remove_depot_id
  coal.save
  ""
end
step("destroy") do
  made = shipment("Spare", mallard)
  made.save
  made.destroy
  ""
end
step("delete") do
  made = shipment("Scrap", mallard)
  made.save
  made.destroy
  ""
end

step("all") { where({}) }
step("find") { found(coal.id) }
step("find_string") { found(BSON::ObjectId.from_string(coal.id.to_s)) }
step("find_two") { where({ "_id" => { "$in" => [coal.id, steel.id] } }) }
step("find_unknown") { found(BSON::ObjectId.from_string("0123456789abcdef01234567")) }
step("find_malformed") { where({ "_id" => "nope" }) }
step("find_by") { where({ "name" => "Coal" }) }
step("find_by_unknown") { where({ "name" => "Tea" }) }
step("where_equal") { where({ "name" => "Coal" }) }
step("where_two_fields") { where({ "name" => "Coal", "hazardous" => true }) }
step("where_chained") { where({ "name" => "Coal", "weight_tons" => 130 }) }
step("where_nil") { where({ "rate" => nil }) }
step("where_alias") { where({ "wb" => "WB-2" }) }
step("where_time") { where({ "departs_at" => Time.utc(2026, 2, 3, 4, 5, 6, 789_000) }) }
step("where_date") { where({ "packed_on" => Time.utc(2026, 2, 1) }) }
step("where_array_member") { where({ "tags" => "bulk" }) }
step("where_hash_path") { where({ "manifest.crew.lead" => "Ada" }) }
step("where_train") { where({ "train_id" => big_boy }) }
["gt", "gte", "lt", "lte", "ne"].each do |op|
  step("symbol_" + op) { where({ "weight_tons" => { "$" + op => 120 } }) }
  step("method_" + op) { where({ "weight_tons" => { "$" + op => 120 } }) }
end
step("where_range_hash") { where({ "weight_tons" => { "$gt" => 4, "$lte" => 130 } }) }
["in", "nin"].each do |op|
  step("symbol_" + op) { where({ "name" => { "$" + op => ["Coal", "Steel"] } }) }
  step("method_" + op) { where({ "name" => { "$" + op => ["Coal", "Steel"] } }) }
end
step("order") { where({}, { "name" => 1 }) }
step("order_by") { where({}, { "name" => -1 }) }
step("order_by_two") { where({}, { "hazardous" => -1, "name" => 1 }) }
step("limit") { where({}, { "name" => 1 }, 0, 2) }
step("skip") { where({}, { "name" => 1 }, 2) }
step("skip_and_limit") { where({}, { "name" => 1 }, 1, 2) }
step("first") { where({}, { "_id" => 1 }, 0, 1) }
step("first_ordered") { where({}, { "name" => -1 }, 0, 1) }
step("first_filtered") { where({ "hazardous" => false }, { "_id" => 1 }, 0, 1) }
step("first_two") { where({}, { "_id" => 1 }, 0, 2) }
step("first_none") { where({ "name" => "Tea" }, { "_id" => 1 }, 0, 1) }
step("last") { where({}, { "_id" => -1 }, 0, 1) }
step("last_ordered") { where({}, { "name" => 1 }, 0, 1) }
step("count") { Mongoid::Store.count(Shipment::COLLECTION, {}).to_s }
step("count_filtered") { Mongoid::Store.count(Shipment::COLLECTION, { "hazardous" => true }).to_s }
step("count_none") { Mongoid::Store.count(Shipment::COLLECTION, { "name" => "Tea" }).to_s }
step("distinct") { Shown.new(TIMES).list(Mongoid::Store.distinct(Shipment::COLLECTION, "name", {})) }
step("distinct_filtered") do
  Shown.new(TIMES).list(Mongoid::Store.distinct(Shipment::COLLECTION, "weight_tons", { "hazardous" => false }))
end
step("destroy_all_filtered") do
  Shipment.where({ "name" => "Ore" }, {}, 0, 0).each { |s| s.destroy }
  ""
end

step("embedded_create_with_parent") do
  made = Shipment.new do |s|
    s.name = "Glass"
    s.train_id = mallard
    s.inspections = [passed("Ann", true), inspection("Bo")]
  end
  made.save
  ""
end
step("embedded_push") do
  steel.push_inspection(passed("Ann", true))
  ""
end
step("embedded_push_method") do
  steel.push_inspection(passed("Bo", false))
  ""
end
step("embedded_push_two") do
  steel.push_inspections([inspection("Cy"), inspection("Di")])
  ""
end
step("embedded_create") do
  steel.push_inspection(passed("Ed", true))
  ""
end
step("embedded_query") { where({ "inspections.inspector" => "Annie" }) }

step("belongs_to_load") { found(coal.id) }
step("belongs_to_assign") do
  coal.train_id = mallard
  coal.save
  ""
end
step("belongs_to_assign_id") do
  coal.train_id = big_boy
  coal.save
  ""
end
step("has_many_load") { where({ "train_id" => big_boy }) }
step("has_many_count") { Mongoid::Store.count(Shipment::COLLECTION, { "train_id" => big_boy }).to_s }
step("has_many_where") { where({ "train_id" => big_boy, "name" => "Coal" }, { "name" => 1 }) }
step("has_many_create") do
  shipment("Tin", scotsman).save
  ""
end
step("has_many_push") do
  made = Shipment.new do |s|
    s.name = "Zinc"
    nil # Spinel 7181da6 refuses a String's assignment as a block's value
  end
  made.train_id = scotsman
  made.save
  ""
end

gold = Shipment.new do |s|
  s.name = "Gold"
  s.price = BigDecimal("1234.50")
  s.train_id = big_boy
end
step("decimal_create") do
  gold.save
  ""
end
step("decimal_find") { found(gold.id) }
step("decimal_where") { where({ "price" => { "$gt" => BigDecimal("1000") } }) }
step("decimal_update") do
  gold.price = BigDecimal("-0.01")
  gold.save
  ""
end
step("decimal_blank") do
  gold.price = nil
  gold.save
  ""
end

depot = BSON::ObjectId.new
iron = shipment("Iron", depot)
step("later_assign_after_new") do
  iron.cargo = "ingots"
  iron.depot_id = BSON::ObjectId.new
  iron.save
  ""
end
step("later_changed_back") do
  iron.cargo = "scrap"
  iron.cargo = "ingots"
  iron.save
  ""
end
step("later_changed_twice") do
  iron.cargo = "scrap"
  iron.rate = 2.5
  iron.cargo = "slabs"
  iron.save
  ""
end
step("later_remove_then_assign") do
  iron.remove_depot_id
  iron.depot_id = BSON::ObjectId.new
  iron.save
  ""
end
step("later_assign_then_remove") do
  iron.depot_id = BSON::ObjectId.new
  iron.remove_depot_id
  iron.save
  ""
end
step("later_update_after_that") do
  iron.cargo = "rods"
  iron.save
  ""
end
old_id = BSON::ObjectId.new
step("later_insert_without_defaults") do
  Mongoid::Store.insert(Shipment::COLLECTION, { "_id" => old_id, "name" => "Old", "train_id" => depot })
  ""
end
old = Shipment.new
step("later_load_without_defaults") do
  doc = Mongoid::Store.find_one(Shipment::COLLECTION, { "_id" => old_id })
  old = Shipment.__from_bson_document(doc) unless doc.nil?
  doc.nil? ? "" : Shown.new(TIMES).documents([doc])
end
step("later_insert_what_was_loaded") do
  doc = old.__to_bson_document
  doc["_id"] = BSON::ObjectId.new
  Mongoid::Store.insert(Shipment::COLLECTION, doc)
  ""
end
step("later_update_what_was_loaded") do
  old.cargo = "rope"
  old.save
  ""
end

Shown.clear(Mongoid::Store.client)
