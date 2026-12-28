# Twin of test/mongoid_census_live_test.rb: the census's commands through
# the mongo gem. Mongoid isn't loaded, only the commands it sent.
require "mongo"
require_relative "../test/mongoid/replay"
Mongo::Logger.logger.level = Logger::WARN

# The replay calls this driver's BSON.decode and BSON.encode, which the
# gem spells differently.
def BSON.decode(bytes)
  BSON::Document.from_bson(BSON::ByteBuffer.new(bytes))
end

def BSON.encode(document)
  document.to_bson.to_s
end

port = ARGV.length > 0 ? ARGV[0].to_i : 27217
client = Mongo::Client.new(["127.0.0.1:#{port}"], database: "census", direct_connection: true)
client.database.drop
CensusReplay.new(client).replay("test/mongoid/census.txt")
client.close
