# Mongo::Index::View: what Collection#indexes returns. create_one,
# create_many, drop_one and drop_all each send one command, and each and
# to_a read listIndexes through a cursor.
require "bson"
require "mongo/errors"
require "mongo/results"
require "mongo/cursor"

module Mongo
  class Error
    # drop_one("*"), which the server would take as every index.
    class MultiIndexDrop < Error
      def initialize
        super("Passing '*' to #drop_one would cause all indexes to be dropped. Please use #drop_all")
      end
    end
  end

  module Index
    # The name that stands for every index in dropIndexes.
    ALL = "*"

    class View
      # options: batch_size.
      def initialize(collection, options = {})
        @collection = collection
        @batch_size = 0
        size = options[:batch_size]
        @batch_size = size if size.is_a?(Integer)
      end

      def collection
        @collection
      end

      # Creates an index on keys, such as { "name" => 1, "rate" => -1 }.
      # options: unique, name, sparse, expire_after (seconds) and
      # background, each sent when it's given, in the order given.
      # Without a name the index gets the gem's, "name_1_rate_-1".
      def create_one(keys, options = {})
        send_create([View.spec(keys, options)])
      end

      # Creates several indexes in one command. Each spec is a Hash with
      # key and create_one's options.
      def create_many(specs)
        raise ArgumentError, "No indexes given" if specs.length == 0
        indexes = []
        specs.each do |s|
          keys = s[:key]
          keys = s["key"] if keys.nil?
          raise ArgumentError, "An index needs a key" if keys.nil?
          indexes.push(View.spec(keys, s))
        end
        send_create(indexes)
      end

      # Drops one index, given its name or its keys.
      def drop_one(name)
        raise Mongo::Error::MultiIndexDrop.new if name == ALL
        send_drop(name)
      end

      # Drops every index but the one on _id.
      def drop_all
        send_drop(ALL)
      end

      # Yields each index as listIndexes describes it. A collection that
      # doesn't exist raises OperationFailure with code 26, as in the gem.
      def each
        cursor = BSON::Document.new
        cursor["batchSize"] = @batch_size if @batch_size > 0
        cmd = BSON::Document.new
        cmd["listIndexes"] = @collection.name
        cmd["cursor"] = cursor
        db = @collection.database.name
        cmd["$db"] = db
        reply = @collection.server.command(cmd)
        Mongo::Cursor.new(@collection.connection, db, reply, @batch_size, 0).each { |doc| yield doc }
        nil
      end

      def to_a
        docs = []
        each { |doc| docs.push(doc) }
        docs
      end

      # One entry of createIndexes' indexes: the key, the options under
      # the server's names, and the name last unless it was given.
      def self.spec(keys, options)
        doc = BSON::Document.new
        doc["key"] = keys
        options.each do |k, v|
          option = k.to_s
          doc[View.server_option(option)] = v unless option == "key"
        end
        doc["name"] = View.index_name(keys) if doc["name"].nil?
        doc
      end

      # The gem passes an option it doesn't know to the server. Here it
      # raises, so an index is never built without something it was
      # asked for.
      def self.server_option(option)
        case option
        when "unique", "name", "sparse", "background" then option
        when "expire_after", "expire_after_seconds" then "expireAfterSeconds"
        else raise ArgumentError, "Index option not supported: " + option
        end
      end

      def self.index_name(keys)
        parts = []
        keys.each { |k, v| parts.push(k.to_s + "_" + v.to_s) }
        parts.join("_")
      end

      def send_create(indexes)
        cmd = BSON::Document.new
        cmd["createIndexes"] = @collection.name
        cmd["indexes"] = indexes
        cmd["$db"] = @collection.database.name
        Mongo::Operation::Result.new(@collection.server.command(cmd))
      end

      def send_drop(index)
        cmd = BSON::Document.new
        cmd["dropIndexes"] = @collection.name
        cmd["index"] = index
        cmd["$db"] = @collection.database.name
        Mongo::Operation::Result.new(@collection.server.command(cmd))
      end
    end
  end
end
