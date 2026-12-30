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

    # The _id is already in doc.
    def self.insert(name, doc)
      collection(name).insert_one(doc)
      nil
    end

    def self.find_one(name, filter)
      collection(name).find(filter).limit(1).first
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

    # One new embedded document, and the parent's changed fields with it.
    def self.push(name, id, field, doc, set)
      change = BSON::Document.new
      change["$push"] = { field => doc }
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
    # The stored names an update sends in $set and in $unset.
    @changed = []
    @removed = []
    # An Array or a Hash can change without being assigned, so a save
    # compares these with what was last stored.
    @stored_tags = nil
    @stored_manifest = nil
    @persisted = false
    yield self if block_given?
    DEFAULTS.each { |name| @names.push(name) unless @names.include?(name) }
  end

  def persisted?
    @persisted
  end

  def __assigned(name, differs)
    @names.push(name) unless @names.include?(name)
    @changed.push(name) if differs && !@changed.include?(name)
    nil
  end

  def name=(value)
    __assigned("name", value != @name)
    @name = value
  end

  def cargo=(value)
    __assigned("cargo", value != @cargo)
    @cargo = value
  end

  def weight_tons=(value)
    __assigned("weight_tons", value != @weight_tons)
    @weight_tons = value
  end

  def hazardous=(value)
    __assigned("hazardous", value != @hazardous)
    @hazardous = value
  end

  def rate=(value)
    __assigned("rate", value != @rate)
    @rate = value
  end

  def departs_at=(value)
    __assigned("departs_at", value != @departs_at)
    @departs_at = value
  end

  def arrives_at=(value)
    __assigned("arrives_at", value != @arrives_at)
    @arrives_at = value
  end

  # A Date field, stored as its midnight in UTC, which is what this holds:
  # Spinel refuses a program with both this driver and Date (README.md,
  # "Spinel notes").
  def packed_on=(value)
    __assigned("packed_on", value != @packed_on)
    @packed_on = value
  end

  def depot_id=(value)
    __assigned("depot_id", value != @depot_id)
    @depot_id = value
  end

  def tags=(value)
    __assigned("tags", value != @tags)
    @tags = value
  end

  def manifest=(value)
    __assigned("manifest", value != @manifest)
    @manifest = value
  end

  # field :wb, as: :waybill
  def waybill=(value)
    __assigned("wb", value != @waybill)
    @waybill = value
  end

  def price=(value)
    __assigned("price", value != @price)
    @price = value
  end

  def train_id=(value)
    __assigned("train_id", value != @train_id)
    @train_id = value
  end

  def inspections=(value)
    __assigned("inspections", true)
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
    @hazardous = v == true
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
    @names = doc.keys
    __stored
  end

  # --- persistence

  # The record now equals its document.
  def __stored
    @changed = []
    @removed = []
    @stored_tags = Shipment.__copy(@tags)
    @stored_manifest = Shipment.__copy(@manifest)
    @persisted = true
    nil
  end

  def self.__copy(value)
    if value.is_a?(Array)
      list = []
      value.each { |v| list.push(Shipment.__copy(v)) }
      list
    elsif value.is_a?(Hash)
      hash = {}
      value.each { |k, v| hash[k] = Shipment.__copy(v) }
      hash
    else
      value
    end
  end

  # The timestamps come after every other field.
  def __insert
    now = Time.now.utc
    @updated_at = now
    @created_at = now
    @names.push("updated_at")
    @names.push("created_at")
    Mongoid::Store.insert(COLLECTION, __to_bson_document)
    __stored
  end

  # The changed fields for $set, with updated_at after them.
  def __changes
    @updated_at = Time.now.utc
    __assigned("updated_at", true)
    set = BSON::Document.new
    @changed.each { |name| __write(set, name) }
    set
  end

  def save
    return __insert unless @persisted
    __assigned("tags", true) if @tags != @stored_tags
    __assigned("manifest", true) if @manifest != @stored_manifest
    return nil if @changed.empty? && @removed.empty?
    unset = BSON::Document.new
    @removed.each { |name| unset[name] = true }
    Mongoid::Store.update(COLLECTION, @id, __changes, unset)
    __stored
  end

  def remove_depot_id
    @depot_id = nil
    @names.delete("depot_id")
    @removed.push("depot_id")
    nil
  end

  def push_inspection(inspection)
    @inspections.push(inspection)
    @names.push("inspections") unless @names.include?("inspections")
    Mongoid::Store.push(COLLECTION, @id, "inspections", inspection.__to_bson_document, __changes)
    __stored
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

# --- showing documents, the same for both runs and for Mongoid's

# Documents as text, in their field order. An id is named by where it
# first appears, and the two timestamps say only whether the document has
# been updated. Every other value is shown whole.
class Shown
  def initialize
    @ids = {}
  end

  def id(id)
    hex = id.to_s
    @ids[hex] = "id" + (@ids.length + 1).to_s unless @ids.key?(hex)
    @ids[hex]
  end

  def document(doc)
    parts = []
    doc.each { |k, v| parts.push(k.to_s + ": " + field(k.to_s, v, doc)) }
    "{" + parts.join(", ") + "}"
  end

  def field(key, value, doc)
    return "<time>" if key == "created_at" && value.is_a?(Time)
    if key == "updated_at" && value.is_a?(Time)
      created = doc["created_at"]
      return created.is_a?(Time) && Shown.millis(value) > Shown.millis(created) ? "<later>" : "<time>"
    end
    value(value)
  end

  def self.millis(time)
    time.to_i * 1000 + time.usec / 1000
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

  def self.documents(docs)
    shown = Shown.new
    lines = []
    docs.each { |doc| lines.push(shown.document(doc)) }
    lines.join("\n")
  end

  def self.shipments(shipments)
    docs = []
    shipments.each { |s| docs.push(s.__to_bson_document) }
    documents(docs)
  end

  # Every document of a client's shipments, and the BSON type of each
  # field, which the server knows: a program sees int32 and int64 alike.
  def self.collection(client)
    docs = []
    client[Shipment::COLLECTION].find({}).sort({ "_id" => 1 }).each { |doc| docs.push(doc) }
    fields = { "$map" => { "input" => { "$objectToArray" => "$$ROOT" }, "in" => { "$type" => "$$this.v" } } }
    reply = client.database.command({ "aggregate" => Shipment::COLLECTION, "cursor" => { "batchSize" => 1000 },
                                      "pipeline" => [{ "$sort" => { "_id" => 1 } },
                                                     { "$project" => { "_id" => 0, "types" => fields } }] }).first
    documents(docs) + "\n" + documents(reply["cursor"]["firstBatch"])
  end
end

# --- the steps

# What a step read, and the collection after it.
class StepResult
  attr_reader :name, :read, :left

  def initialize(name, read, left)
    @name = name
    @read = read
    @left = left
  end
end

STEPS = []

def step(name)
  sleep(0.002) # so an update's time is later than the insert's
  read = yield
  STEPS.push(StepResult.new(name, read, Shown.collection(Mongoid::Store.client)))
  puts name + (read == "" ? "" : ":\n" + read)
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

Mongoid::Store.configure(ENV.fetch("MONGODB_URI", "mongodb://127.0.0.1:27017/examples"))
Mongoid::Store.collection(Shipment::COLLECTION).drop
big_boy = BSON::ObjectId.new
mallard = BSON::ObjectId.new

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
  s = Shipment.new do |n|
    n.name = "Grain"
    n.cargo = nil
    n.rate = nil
    n.train_id = mallard
  end
  s.save
  ""
end
step("create_out_of_order") do
  s = Shipment.new do |n|
    n.rate = 1.5
    n.cargo = "oats"
    n.name = "Oats"
    n.train_id = mallard
  end
  s.save
  ""
end
# A form's Strings, as Mongoid's casts leave them.
step("create_from_form") do
  s = Shipment.new do |n|
    n.name = "Hay"
    n.cargo = ""
    n.weight_tons = nil
    n.hazardous = false
    n.rate = nil
    n.train_id = BSON::ObjectId.from_string(mallard.to_s)
  end
  s.save
  ""
end
step("create_int64") do
  s = Shipment.new do |n|
    n.name = "Ore"
    n.weight_tons = 2_147_483_648
    n.train_id = mallard
  end
  s.save
  ""
end
step("create_int32_max") do
  s = Shipment.new do |n|
    n.name = "Sand"
    n.weight_tons = 2_147_483_647
    n.train_id = mallard
  end
  s.save
  ""
end
step("create_by_train_id") do
  s = Shipment.new do |n|
    n.name = "Salt"
    n.weight_tons = 5
    n.train_id = mallard
  end
  s.save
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
  Shown.shipments([coal])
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
  s = shipment("Spare", mallard)
  s.save
  s.destroy
  ""
end

step("all") { Shown.shipments(Shipment.where({}, {}, 0, 0)) }
step("find") do
  found = Shipment.find(coal.id)
  found.nil? ? "" : Shown.shipments([found])
end
step("find_unknown") do
  Shipment.find(BSON::ObjectId.from_string("0123456789abcdef01234567")).nil? ? "" : "found"
end
step("where_nil") { Shown.shipments(Shipment.where({ "rate" => nil }, {}, 0, 0)) }
step("where_range_hash") { Shown.shipments(Shipment.where({ "weight_tons" => { "$gt" => 4, "$lte" => 130 } }, {}, 0, 0)) }
step("symbol_in") { Shown.shipments(Shipment.where({ "name" => { "$in" => ["Coal", "Steel"] } }, {}, 0, 0)) }
step("order_by_two") { Shown.shipments(Shipment.where({}, { "hazardous" => -1, "name" => 1 }, 0, 0)) }
step("skip_and_limit") { Shown.shipments(Shipment.where({}, { "name" => 1 }, 1, 2)) }
step("count") { Mongoid::Store.count(Shipment::COLLECTION, {}).to_s }
step("count_filtered") { Mongoid::Store.count(Shipment::COLLECTION, { "hazardous" => true }).to_s }
step("count_none") { Mongoid::Store.count(Shipment::COLLECTION, { "name" => "Tea" }).to_s }
step("distinct") { Shown.new.list(Mongoid::Store.distinct(Shipment::COLLECTION, "name", {})) }
step("distinct_filtered") do
  Shown.new.list(Mongoid::Store.distinct(Shipment::COLLECTION, "weight_tons", { "hazardous" => false }))
end

step("embedded_create_with_parent") do
  ann = inspection("Ann")
  ann.passed = true
  s = Shipment.new do |n|
    n.name = "Glass"
    n.train_id = mallard
    n.inspections = [ann, inspection("Bo")]
  end
  s.save
  ""
end
step("embedded_push") do
  ann = inspection("Ann")
  ann.passed = true
  steel.push_inspection(ann)
  ""
end
step("embedded_push_method") do
  bo = inspection("Bo")
  bo.passed = false
  steel.push_inspection(bo)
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
step("decimal_find") do
  found = Shipment.find(gold.id)
  found.nil? ? "" : Shown.shipments([found])
end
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
