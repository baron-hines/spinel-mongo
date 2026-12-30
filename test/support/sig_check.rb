# Checks sig/mongo.rbs against the driver, under CRuby and a pretend
# mongod: each method is there with as many required and optional
# arguments; calls of each, in every form its types allow, keep to the
# types; and each side of a union or an optional type is seen. Run by
# test/sig_test.rb, which says what this can't find.
$LOAD_PATH.unshift(File.expand_path("../..", __dir__))
require_relative "sigs"
require "mongo/client"
require_relative "fake_mongod"

MONGOD = FakeMongod.new(16 * 1024 * 1024, 48_000_000, 100_000)

module Mongo
  class Client
    def default_connector
      FakeConnector.new(MONGOD)
    end
  end
end

# The methods with a type that says nothing: anything may go in or come
# out, or, for each, nobody should use what it returns.
UNTYPED = ["BSON::Document#[]", "BSON::Document#[]=", "BSON::ObjectId#==", "Mongo::Collection::View#each"].freeze

sigs = Sigs.new
wrong = []
sigs.entries.each do |e|
  owner = Object.const_get(e.owner)
  found = e.singleton ? owner.method(e.name) : owner.instance_method(e.name)
  kinds = found.parameters.map(&:first)
  has = [kinds.count(:req), kinds.count(:opt)]
  type = e.type.type
  says = [type.required_positionals.length, type.optional_positionals.length]
  wrong << "#{e.label} takes #{has[0]} required and #{has[1]} optional, not #{says[0]} and #{says[1]}" if has != says
  wrong << "#{e.label} has more than one type" if e.definition.method_types.length > 1
  sigs.watch(e)
rescue NameError
  wrong << "#{e.label} isn't in the driver"
end
File.read(Sigs::FILE).gsub(/^ *#.*/, "").scan(/\b(?:Mongo|BSON)(?:::[A-Z]\w*)+/).uniq.each do |name|
  wrong << "#{name} isn't in the driver" unless Object.const_defined?(name)
end

# Every form of every method.
id = BSON::ObjectId.new
BSON::ObjectId.new(nil)
BSON::ObjectId.new(id.data)
id == BSON::ObjectId.from_string(id.to_s)
BSON::Document.new
BSON::Document.new(nil)
doc = BSON::Document.new({ "a" => 1 })
doc = BSON::Document.new({ a: 1 }) if doc.key?("a") && doc.key?(:a)
doc["b"] = doc[:a]
doc[:b] = doc["b"]
BSON.decode(BSON.encode(doc))
price = BSON::Decimal128.new("1.5")
BSON::Decimal128.new(price.to_big_decimal)
BSON::Decimal128.new(price.to_s, nil)
BSON::Decimal128.new("", price.data)

Mongo::Client.new("mongodb://127.0.0.1:27017/sigs", {}, nil).close
client = Mongo::Client.new(["127.0.0.1:27017"], { database: "sigs" })
client.use(:other)
client.use("other")
client.database.name
client.database.command({ "ping" => 1 }).first
client.database.command({ ping: 1 }, {})
client["things"]
things = client[:things]
things.insert_one({ "_id" => id, "n" => 1 })
things.insert_one({ n: 2 }, {})
things.update_one({ "n" => 1 }, { "$set" => { "m" => 1 } })
things.update_one({ n: 1 }, { "$set": { "m" => 1 } }, {})
things.count_documents
things.count_documents({ "n" => 1 })
things.count_documents({ n: 1 }, {})
things.distinct("n")
things.distinct(:n, nil)
things.distinct("n", { "n" => 1 })
things.distinct("n", { n: 1 }, {})
things.find.each { |d| d }
things.find(nil).sort({ "n" => 1 }).skip(0).limit(1).first
things.find({ "n" => 99 }).sort({ n: 1 }).first
things.find({ n: 1 }, {}).first
things.delete_one
things.delete_one(nil)
things.delete_one({ "n" => 1 })
things.delete_one({ n: 1 }, {})
things.drop
MONGOD.drop_missing = true
things.drop({})
client.close

# The sides of a type, each of which some call must show.
def sides(type)
  case type
  when RBS::Types::Optional then sides(type.type) + [RBS::Types::Bases::Nil.new(location: nil)]
  when RBS::Types::Union then type.types.flat_map { |t| sides(t) }
  else [type]
  end
end

def vague?(type)
  type.is_a?(RBS::Types::Bases::Any) || type.is_a?(RBS::Types::Bases::Void)
end

sigs.entries.each do |e|
  calls = sigs.seen[e.label]
  wrong << "#{e.label} isn't called here" if calls.empty?
  next if calls.empty?
  places = e.positionals.each_with_index.map { |p, i| [p.type, "argument #{i + 1}", calls.select { |a, _| a.length > i }.map { |a, _| a[i] }] }
  places << [e.type.type.return_type, "return", calls.map(&:last)] unless e.name == :initialize
  places.each do |type, place, values|
    wrong << "#{e.label}'s #{place} is untyped" if vague?(type) && !UNTYPED.include?(e.label)
    sides(type).each do |side|
      wrong << "no call shows #{side} as #{e.label}'s #{place}" unless vague?(side) || values.any? { |v| sigs.match?(v, side) }
    end
  end
end

wrong.each { |w| puts "sig/mongo.rbs: " + w }
exit(1) unless sigs.report($stdout) && wrong.empty?
