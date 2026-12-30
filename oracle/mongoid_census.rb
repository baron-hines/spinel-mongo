# The census: every command Mongoid 9.1.1 sends for the constructs
# Roundhouse will support, one line per command in test/mongoid/census.txt:
#
#   <step> <command name> <the command as BSON, in hex>
#
# without the fields that belong to the session and the envelope (lsid,
# $clusterTime, txnNumber, $db). A step that sends nothing has one line,
# "<step> - -". test/mongoid/README.md says what the steps cover.
#
# Usage: BUNDLE_GEMFILE=oracle/Gemfile bundle exec ruby oracle/mongoid_census.rb PORT [OUT]
#
# It starts its own mongod on PORT, as a one-node replica set, so
# Mongoid uses sessions as it does in an app. ObjectIds come from a
# counter and the clock is set by hand, a minute later at each step, so
# every run writes the same bytes.
require "mongoid"
require "active_support/testing/time_helpers"

PORT = (ARGV[0] || 27224).to_i
OUT = ARGV[1] || "test/mongoid/census.txt"
DIR = "build/oracle/mongoid_census"
SESSION_FIELDS = %w[lsid $clusterTime txnNumber $db].freeze

Mongo::Logger.logger.level = Logger::FATAL
Mongoid.logger = Logger.new(File::NULL)
Time.zone = "UTC"

# ObjectIds in order: 65000000 00000000 00000001, ...
module CountedIds
  def next_object_id(_time = nil)
    @census_count = (@census_count || 0) + 1
    ["65000000" + @census_count.to_s(16).rjust(16, "0")].pack("H*")
  end
end
BSON::ObjectId::Generator.prepend(CountedIds) if defined?(BSON::ObjectId::Generator)

class Train
  include Mongoid::Document
  field :number, type: String
  has_many :shipments, dependent: :restrict_with_error
  index({ number: 1 }, unique: true)
end

class Shipment
  include Mongoid::Document
  include Mongoid::Timestamps
  field :name, type: String
  field :cargo, type: String
  field :weight_tons, type: Integer
  field :hazardous, type: Mongoid::Boolean, default: false
  field :rate, type: Float
  field :departs_at, type: Time
  field :arrives_at, type: DateTime
  field :packed_on, type: Date
  field :depot_id, type: BSON::ObjectId
  field :tags, type: Array
  field :manifest, type: Hash
  field :wb, as: :waybill, type: String, default: -> { "WB-0" }
  field :price, type: BigDecimal
  belongs_to :train
  embeds_many :inspections
  accepts_nested_attributes_for :inspections, allow_destroy: true
  validates :name, presence: true
  index({ name: 1, rate: -1 }, name: "by_name_and_rate", sparse: true)
  # Ten years, so the server's TTL thread never removes a census document.
  index({ departs_at: 1 }, expire_after_seconds: 315_360_000)
  index({ train_id: 1 }, background: true)
end

class Inspection
  include Mongoid::Document
  field :inspector, type: String
  field :passed, type: Mongoid::Boolean
  embedded_in :shipment
end

# Train and Shipment again on the same collections, a pair of classes for
# each option a class can only have one of, so each pair sends what Train
# and Shipment would with that option.
def train_with(name, load_name = nil, &body)
  train = Object.const_set(name, Class.new)
  train.class_eval do
    include Mongoid::Document
    store_in collection: "trains"
    field :number, type: String
  end
  unless load_name.nil?
    Object.const_set(load_name, Class.new).class_eval do
      include Mongoid::Document
      store_in collection: "shipments"
      field :name, type: String
      belongs_to :train, class_name: name.to_s, inverse_of: load_name == :LoadOne ? :only_load : :loads, optional: true
    end
  end
  train.class_eval(&body)
end

{ Destroy: :destroy, DeleteAll: :delete_all, Nullify: :nullify,
  RestrictException: :restrict_with_exception }.each do |suffix, option|
  train_with(:"Train#{suffix}", :"Load#{suffix}") do
    has_many :loads, class_name: "Load#{suffix}", foreign_key: :train_id, inverse_of: :train, dependent: option
  end
end
train_with(:TrainOne, :LoadOne) do
  has_one :only_load, class_name: "LoadOne", foreign_key: :train_id, inverse_of: :train, dependent: :destroy
end
train_with(:TrainNested, :LoadNested) do
  has_many :loads, class_name: "LoadNested", foreign_key: :train_id, inverse_of: :train
  accepts_nested_attributes_for :loads, allow_destroy: true
end
train_with(:TrainUnique) { validates :number, uniqueness: true }

class Seal
  include Mongoid::Document
  field :code, type: String
  embedded_in :crate
  before_save { true }
end

class Crate
  include Mongoid::Document
  field :label, type: String
  embeds_one :seal, store_as: "s", cascade_callbacks: true
  belongs_to :train, optional: true
end

class Recorder
  attr_reader :lines

  def initialize
    @lines = []
    @step = nil
    @sent = 0
  end

  def started(event)
    return if @step.nil?
    command = BSON::Document.new
    event.command.each { |k, v| command[k] = v unless SESSION_FIELDS.include?(k.to_s) }
    # The server picks cursor ids at random, so getMore's is written as 1.
    command["getMore"] = BSON::Int64.new(1) if command.key?("getMore")
    @lines << "#{@step} #{event.command_name} #{command.to_bson.to_s.unpack1('H*')}"
    @sent += 1
  end

  def succeeded(_event); end
  def failed(_event); end

  def step(name)
    abort("census: step #{name} twice") if @lines.any? { |l| l.start_with?("#{name} ") }
    CLOCK.tick
    @step = name
    @sent = 0
    yield
  ensure
    @lines << "#{name} - -" if @sent == 0
    @step = nil
  end
end

class Clock
  include ActiveSupport::Testing::TimeHelpers

  def initialize(start)
    @now = start
  end

  def tick
    @now += 60
    travel_back
    travel_to(@now, with_usec: true)
  end

  def stop
    travel_back
  end
end

system("rm -rf #{DIR} && mkdir -p #{DIR}/db")
system("mongod --port #{PORT} --bind_ip 127.0.0.1 --dbpath #{DIR}/db --fork " \
       "--logpath #{DIR}/mongod.log --wiredTigerCacheSizeGB 0.25 --replSet census " \
       "> /dev/null 2>&1") or abort("census: mongod --replSet did not start")
at_exit do
  Mongoid.default_client.close rescue nil
  system("mongod --shutdown --dbpath #{DIR}/db > /dev/null 2>&1")
end

direct = Mongo::Client.new(["127.0.0.1:#{PORT}"], database: "admin", direct_connection: true)
direct.database.command(replSetInitiate: { "_id" => "census",
                                           "members" => [{ "_id" => 0, "host" => "127.0.0.1:#{PORT}" }] })
100.times do
  break if direct.database.command(hello: 1).first["isWritablePrimary"]
  sleep(0.1)
end
direct.close

Mongoid.configure do |config|
  config.load_configuration(
    clients: { default: { uri: "mongodb://127.0.0.1:#{PORT}/census?replicaSet=census" } }
  )
end

CLOCK = Clock.new(Time.utc(2026, 1, 2, 3, 4, 5.678r))
R = Recorder.new
Mongoid.default_client.subscribe(Mongo::Monitoring::COMMAND, R)

def step(name, &block)
  R.step(name, &block)
end

# Runs the block and stops the census unless it raises error.
def raises(error)
  yield
rescue error
  nil
else
  abort("census: #{error} not raised")
end

def check(what)
  abort("census: expected #{what}") unless yield
end

# --- indexes, first, as an app's db:mongoid:create_indexes would be

step("create_indexes_train") { Train.create_indexes }
step("create_indexes_shipment") { Shipment.create_indexes }

# --- persistence

big_boy = mallard = scotsman = nil
step("train_create") { big_boy = Train.create!(number: "4014") }
step("train_create_second") { mallard = Train.create!(number: "4468") }
step("train_create_duplicate") do
  raises(Mongo::Error::OperationFailure) { Train.create!(number: "4014") }
end
step("train_new_save") { (scotsman = Train.new(number: "4472")).save! }

coal = steel = nil
step("create_every_type") do
  coal = Shipment.create!(
    name: "Coal", cargo: "anthracite", weight_tons: 120, hazardous: true, rate: 12.5,
    departs_at: Time.utc(2026, 2, 3, 4, 5, 6.789r), arrives_at: DateTime.new(2026, 2, 4, 5, 6, 7),
    packed_on: Date.new(2026, 2, 1), depot_id: BSON::ObjectId.new, tags: ["bulk", 7, nil],
    manifest: { "wagons" => 12, "crew" => { "lead" => "Ada" } }, waybill: "WB-1", train: big_boy
  )
end
step("create_defaults") { steel = Shipment.create!(name: "Steel", train: big_boy) }
step("create_explicit_nil") { Shipment.create!(name: "Grain", cargo: nil, rate: nil, train: mallard) }
step("create_out_of_order") { Shipment.create!(rate: 1.5, cargo: "oats", name: "Oats", train: mallard) }
step("create_from_form") do
  Shipment.create!("name" => "Hay", "cargo" => "", "weight_tons" => "", "hazardous" => "0", "rate" => "",
                   "train_id" => mallard.id.to_s)
end
step("create_int64") { Shipment.create!(name: "Ore", weight_tons: 2**31, train: mallard) }
step("create_int32_max") { Shipment.create!(name: "Sand", weight_tons: 2**31 - 1, train: mallard) }
step("create_invalid") { check("invalid") { !Shipment.create(cargo: "none", train: mallard).persisted? } }
step("create_by_train_id") { Shipment.create!(name: "Salt", weight_tons: 5, train_id: mallard.id) }
step("create_no_train") { check("invalid") { !Shipment.create(name: "Lost").persisted? } }

step("update_one_field") { coal.update!(cargo: "bituminous") }
step("update_blanked") { coal.update!(rate: nil) }
step("update_blanked_string") { coal.update!(cargo: "") }
step("update_set_and_blank") { coal.update(weight_tons: 130, cargo: nil) }
step("update_nothing") { coal.update!(weight_tons: 130) }
step("update_invalid") { check("invalid") { !coal.update(name: "") } }
step("reload") { coal.reload }
step("save_array_and_hash") do
  coal.tags << "late"
  coal.manifest["wagons"] = 13
  coal.save!
end
step("update_alias") { coal.update!(waybill: "WB-2") }
step("remove_attribute") do
  coal.remove_attribute(:depot_id)
  coal.save!
end
step("destroy") { Shipment.create!(name: "Spare", train: mallard).destroy }
step("delete") { Shipment.create!(name: "Scrap", train: mallard).delete }

# --- finders and operators

step("all") { Shipment.all.to_a }
step("all_batches") { Shipment.all.batch_size(2).to_a }
step("find") { Shipment.find(coal.id) }
step("find_string") { Shipment.find(coal.id.to_s) }
step("find_two") { Shipment.find(coal.id, steel.id) }
step("find_unknown") do
  raises(Mongoid::Errors::DocumentNotFound) { Shipment.find("0123456789abcdef01234567") }
end
step("find_malformed") { raises(Mongoid::Errors::DocumentNotFound) { Shipment.find("nope") } }
step("find_by") { Shipment.find_by(name: "Coal") }
step("find_by_unknown") { raises(Mongoid::Errors::DocumentNotFound) { Shipment.find_by(name: "Tea") } }
step("where_equal") { Shipment.where(name: "Coal").to_a }
step("where_two_fields") { Shipment.where(name: "Coal", hazardous: true).to_a }
step("where_chained") { Shipment.where(name: "Coal").where(weight_tons: 130).to_a }
step("where_nil") { Shipment.where(rate: nil).to_a }
step("where_alias") { Shipment.where(waybill: "WB-2").to_a }
step("where_time") { Shipment.where(departs_at: Time.utc(2026, 2, 3, 4, 5, 6.789r)).to_a }
step("where_date") { Shipment.where(packed_on: Date.new(2026, 2, 1)).to_a }
step("where_array_member") { Shipment.where(tags: "bulk").to_a }
step("where_hash_path") { Shipment.where("manifest.crew.lead" => "Ada").to_a }
step("where_train") { Shipment.where(train_id: big_boy.id).to_a }
%i[gt gte lt lte ne].each do |op|
  step("symbol_#{op}") { Shipment.where(:weight_tons.send(op) => 120).to_a }
  step("method_#{op}") { Shipment.send(op, weight_tons: 120).to_a } unless op == :ne
end
step("method_ne") { Shipment.ne(weight_tons: 120).to_a }
step("where_range_hash") { Shipment.where(weight_tons: { "$gt" => 4, "$lte" => 130 }).to_a }
step("symbol_in") { Shipment.where(:name.in => %w[Coal Steel]).to_a }
step("symbol_nin") { Shipment.where(:name.nin => %w[Coal Steel]).to_a }
step("method_in") { Shipment.in(name: %w[Coal Steel]).to_a }
step("method_nin") { Shipment.nin(name: %w[Coal Steel]).to_a }
step("order") { Shipment.order(name: :asc).to_a }
step("order_by") { Shipment.order_by(name: :desc).to_a }
step("order_by_two") { Shipment.order_by(hazardous: :desc, name: :asc).to_a }
step("limit") { Shipment.order(name: :asc).limit(2).to_a }
step("skip") { Shipment.order(name: :asc).skip(2).to_a }
step("skip_and_limit") { Shipment.order(name: :asc).skip(1).limit(2).to_a }
step("first") { Shipment.first }
step("first_ordered") { Shipment.order(name: :desc).first }
step("first_filtered") { Shipment.where(hazardous: false).first }
step("first_two") { Shipment.first(2) }
step("first_none") { Shipment.where(name: "Tea").first }
step("last") { Shipment.last }
step("last_ordered") { Shipment.order(name: :desc).last }
step("count") { Shipment.count }
step("count_filtered") { Shipment.where(hazardous: true).count }
step("count_none") { Shipment.where(name: "Tea").count }
step("exists") { Shipment.exists? }
step("exists_filtered") { Shipment.where(name: "Coal").exists? }
step("exists_id") { Shipment.exists?(coal.id) }
step("exists_none") { Shipment.where(name: "Tea").exists? }
step("pluck") { Shipment.pluck(:name) }
step("pluck_two") { Shipment.order(name: :asc).pluck(:name, :weight_tons) }
step("pluck_missing") { Shipment.pluck(:rate) }
step("distinct") { Shipment.distinct(:name) }
step("distinct_filtered") { Shipment.where(hazardous: false).distinct(:weight_tons) }
step("delete_all_filtered") { Shipment.where(name: "Sand").delete_all }
step("destroy_all_filtered") { Shipment.where(name: "Ore").destroy_all }

# --- embedded documents: a parent, then each change to its children

step("embedded_create_with_parent") do
  Shipment.create!(name: "Glass", train: mallard,
                   inspections: [Inspection.new(inspector: "Ann", passed: true), Inspection.new(inspector: "Bo")])
end
step("embedded_push") { steel.inspections << Inspection.new(inspector: "Ann", passed: true) }
step("embedded_push_method") { steel.inspections.push(Inspection.new(inspector: "Bo", passed: false)) }
step("embedded_push_two") do
  steel.inspections.concat([Inspection.new(inspector: "Cy"), Inspection.new(inspector: "Di")])
end
step("embedded_create") { steel.inspections.create!(inspector: "Ed", passed: true) }
step("embedded_build_save_parent") do
  steel.inspections.build(inspector: "Flo")
  steel.save!
end
step("embedded_build_two_save_parent") do
  steel.inspections.build(inspector: "Gus")
  steel.inspections.build(inspector: "Hal")
  steel.save!
end
step("embedded_build_save_child") { steel.inspections.build(inspector: "Ivy").save! }
step("embedded_update_child") { steel.inspections[1].update!(passed: true) }
step("embedded_blank_child_field") { steel.inspections[1].update!(passed: nil) }
step("embedded_change_save_parent") do
  steel.inspections[0].inspector = "Anna"
  steel.save!
end
step("embedded_change_two_save_parent") do
  steel.inspections[0].passed = false
  steel.inspections[2].inspector = "Cyd"
  steel.save!
end
step("embedded_change_parent_and_child") do
  steel.cargo = "beams"
  steel.inspections[0].passed = true
  steel.save!
end
step("embedded_change_and_add") do
  steel.inspections[0].inspector = "Annie"
  steel.inspections.build(inspector: "Jo")
  steel.save!
end
step("embedded_destroy_child") { steel.inspections[1].destroy }
step("embedded_delete") { steel.inspections.delete(steel.inspections[1]) }
step("embedded_find_and_where") do
  steel.inspections.find(steel.inspections[0].id)
  steel.inspections.where(inspector: "Annie").order_by(inspector: :asc).to_a
end
step("embedded_query") { Shipment.where("inspections.inspector" => "Annie").to_a }
step("embedded_destroy_all_filtered") { steel.inspections.where(inspector: "Ed").destroy_all }
step("embedded_delete_all_filtered") { steel.inspections.where(inspector: "Flo").delete_all }
step("embedded_replace") { steel.inspections = [Inspection.new(inspector: "Kim", passed: true), Inspection.new(inspector: "Lu")] }

step("nested_add") { steel.update!(inspections_attributes: [{ inspector: "Mo", passed: "1" }]) }
step("nested_change") do
  steel.update!(inspections_attributes: { "0" => { id: steel.inspections[0].id.to_s, passed: "0" } })
end
step("nested_remove") do
  steel.update!(inspections_attributes: { "0" => { id: steel.inspections[1].id.to_s, _destroy: "1" } })
end
step("nested_remove_two") do
  steel.update!(inspections_attributes: [{ inspector: "Ned" }, { inspector: "Oz" }])
  steel.update!(inspections_attributes: steel.inspections.last(2).map { |i| { id: i.id.to_s, _destroy: "1" } })
end
step("nested_add_change_remove") do
  first, second = steel.inspections.to_a
  steel.update!(cargo: "rails",
                inspections_attributes: { "0" => { id: first.id.to_s, inspector: "Kit" },
                                          "1" => { id: second.id.to_s, _destroy: "1" },
                                          "2" => { inspector: "Pat", passed: "1" } })
end
step("nested_create_parent") do
  Shipment.create!(name: "Slate", train: scotsman, inspections_attributes: [{ inspector: "Quin", passed: "1" }])
end
step("embedded_clear") { steel.inspections.clear }

crate = nil
step("embeds_one_create") { crate = Crate.create!(label: "A", seal: Seal.new(code: "s1")) }
step("embeds_one_change") do
  crate.seal.code = "s2"
  crate.save!
end
step("embeds_one_replace") { crate.seal = Seal.new(code: "s3") }
step("embeds_one_remove") { crate.seal = nil }
step("embeds_one_build") { crate.create_seal(code: "s4") }
step("embeds_one_destroy") { crate.seal.destroy }

# --- referenced relations

step("belongs_to_load") { Shipment.find(coal.id).train.number }
step("belongs_to_assign") { coal.update!(train: mallard) }
step("belongs_to_assign_id") { coal.update!(train_id: big_boy.id) }
step("has_many_load") { Train.find(big_boy.id).shipments.to_a }
step("has_many_count") { Train.find(big_boy.id).shipments.count }
step("has_many_where") { Train.find(big_boy.id).shipments.where(name: "Coal").order(name: :asc).to_a }
step("has_many_create") { Train.find(scotsman.id).shipments.create!(name: "Tin") }
step("has_many_push") { Train.find(scotsman.id).shipments << Shipment.new(name: "Zinc") }
step("has_one_load") { TrainOne.find(scotsman.id).only_load }
step("has_one_assign") { TrainOne.find(scotsman.id).only_load = LoadOne.new(name: "Only") }
nested = nil
step("nested_referenced_add") do
  nested = TrainNested.create!(number: "5000", loads_attributes: [{ name: "One" }, { name: "Two" }])
end
step("nested_referenced_change_remove") do
  one, two = nested.loads.to_a
  nested.update!(loads_attributes: { "0" => { id: one.id.to_s, name: "Uno" }, "1" => { id: two.id.to_s, _destroy: "1" } })
end
step("includes_belongs_to") { Shipment.includes(:train).each { |s| s.train.number } }
step("includes_has_many") { Train.includes(:shipments).each { |t| t.shipments.to_a } }
step("includes_filtered") { Shipment.where(name: "Coal").includes(:train).to_a }
step("uniqueness_create") { TrainUnique.create!(number: "9000") }
step("uniqueness_taken") { check("invalid") { !TrainUnique.create(number: "9000").persisted? } }
step("uniqueness_update") { TrainUnique.find_by(number: "9000").update!(number: "9001") }

# --- dependent:, each over a train with two loads, then over one with none

step("dependent_restrict_error_train") { check("restricted") { !Train.find(mallard.id).destroy } }
step("dependent_restrict_error_none") { Train.create!(number: "1").destroy }
{ destroy: [TrainDestroy, LoadDestroy], delete_all: [TrainDeleteAll, LoadDeleteAll],
  nullify: [TrainNullify, LoadNullify] }.each_with_index do |(option, (klass, load_class)), i|
  train = nil
  step("dependent_#{option}_setup") do
    train = klass.create!(number: (100 + i).to_s)
    2.times { |n| load_class.create!(name: "Load #{n}", train_id: train.id) }
  end
  step("dependent_#{option}") { klass.find(train.id).destroy }
  step("dependent_#{option}_none") { klass.create!(number: (200 + i).to_s).destroy }
end
step("dependent_restrict_exception") do
  raises(Mongoid::Errors::DeleteRestriction) { TrainRestrictException.find(mallard.id).destroy }
end
step("dependent_restrict_exception_none") { TrainRestrictException.create!(number: "300").destroy }
step("dependent_has_one") do
  train = TrainOne.create!(number: "400")
  LoadOne.create!(name: "Lone", train_id: train.id)
  TrainOne.find(train.id).destroy
end
step("dependent_delete_skips") { Train.find(mallard.id).delete }

# --- Decimal128, kept to steps of its own

gold = nil
step("decimal_create") { gold = Shipment.create!(name: "Gold", price: BigDecimal("1234.50"), train: big_boy) }
step("decimal_find") { check("a price") { Shipment.find(gold.id).price == BigDecimal("1234.5") } }
step("decimal_where") { Shipment.where(:price.gt => BigDecimal("1000")).to_a }
step("decimal_update") { gold.update!(price: BigDecimal("-0.01")) }
step("decimal_blank") { gold.update!(price: nil) }

# --- indexes again, now over data, and the end of a test's database

step("remove_indexes") { Train.remove_indexes }
step("create_indexes_over_duplicates") do
  2.times { Train.create!(number: "77") }
  raises(Mongo::Error::OperationFailure) { Train.create_indexes }
end
step("delete_all") { Train.delete_all }
step("drop_collection") { Train.collection.drop }
step("drop_database") { Mongoid.default_client.database.drop }

# --- added after the rest, and kept last so the lines above don't change

depot = later = old = nil
step("later_train") { depot = Train.create!(number: "8000") }
step("later_assign_after_new") do
  later = Shipment.new(name: "Iron", train: depot)
  later.cargo = "ingots"
  later.depot_id = BSON::ObjectId.new
  later.save!
end
step("later_changed_back") do
  later.cargo = "scrap"
  later.cargo = "ingots"
  later.save!
end
step("later_changed_twice") do
  later.cargo = "scrap"
  later.rate = 2.5
  later.cargo = "slabs"
  later.save!
end
step("later_remove_then_assign") do
  later.remove_attribute(:depot_id)
  later.depot_id = BSON::ObjectId.new
  later.save!
end
step("later_assign_then_remove") do
  later.depot_id = BSON::ObjectId.new
  later.remove_attribute(:depot_id)
  later.save!
end
step("later_update_after_that") { later.update!(cargo: "rods") }
# A document written before Shipment had its defaults.
step("later_insert_without_defaults") do
  old = BSON::ObjectId.new
  Shipment.collection.insert_one("_id" => old, "name" => "Old", "train_id" => depot.id)
end
step("later_load_without_defaults") { old = Shipment.find(old) }
# What Mongoid holds after the load, written as a document of its own.
step("later_insert_what_was_loaded") do
  Shipment.collection.insert_one(old.as_document.merge("_id" => BSON::ObjectId.new))
end
step("later_update_what_was_loaded") { old.update!(cargo: "rope") }

CLOCK.stop
Mongoid.default_client.close
File.write(OUT, R.lines.join("\n") + "\n")
puts "#{R.lines.length} lines, #{R.lines.map { |l| l.split(' ')[0] }.uniq.length} steps"
