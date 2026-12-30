# Live: every command Mongoid sent in test/mongoid/census.txt, sent again
# through Database#command to a fresh mongod, with each reply printed.
# oracle/mongoid_census_live.rb does the same through the mongo gem.
# test/mongoid/README.md says what the census covers. Spinel-only, like
# the other live tests.
require "mongo"
require_relative "support/live_mongod"
require_relative "mongoid/replay"

PORT = 27330
CENSUS = "test/mongoid/census.txt"

live_mongod_start("mongoid_census", PORT)
client = Mongo::Client.new(["127.0.0.1:" + PORT.to_s], database: "census", direct_connection: true)
CensusReplay.new(client).replay(CENSUS)
client.close
live_mongod_stop("mongoid_census")
