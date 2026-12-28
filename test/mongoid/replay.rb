# Replays test/mongoid/census.txt through a client and prints each
# reply. test/mongoid_census_live_test.rb runs it compiled, through this
# driver, and oracle/mongoid_census_live.rb under CRuby, through the gem.
#
# What a run can't repeat is masked: times, cursor ids, and the fields a
# replica set adds to every reply. ObjectIds print as id1, id2, ... in the
# order they are first seen, so two different ids never look the same.

# The commands the driver can't build yet, as "<step> <command>", with
# what they wait for. Neither run sends them.
CENSUS_GAPS = {
  "decimal_create insert" => "Decimal128, Phase 14",
  "decimal_where find" => "Decimal128, Phase 14",
  "decimal_update update" => "Decimal128, Phase 14"
}

class CensusReplay
  def initialize(client)
    @database = client.database
    @ids = {}
    @cursor = 0
  end

  def id_name(id)
    hex = id.to_s
    @ids[hex] = "id" + (@ids.length + 1).to_s unless @ids.key?(hex)
    @ids[hex]
  end

  def show_hash(doc)
    parts = []
    doc.each { |k, v| parts.push(k.to_s + ": " + show(v)) }
    "{" + parts.join(", ") + "}"
  end

  def show_array(list)
    parts = []
    list.each { |v| parts.push(show(v)) }
    "[" + parts.join(", ") + "]"
  end

  def show(v)
    if v.is_a?(Hash)
      show_hash(v)
    elsif v.is_a?(Array)
      show_array(v)
    elsif v.is_a?(BSON::ObjectId)
      id_name(v)
    elsif v.is_a?(Time)
      "<time>"
    elsif v.is_a?(String)
      "\"" + v + "\""
    elsif v.nil?
      "null"
    else
      v.to_s
    end
  end

  # The reply without what a replica set adds, remembering its cursor id
  # for the next getMore.
  def show_reply(reply)
    parts = []
    reply.each do |k, v|
      next if k == "$clusterTime" || k == "operationTime"
      if k == "cursor" && v.is_a?(Hash)
        parts.push("cursor: " + show_cursor(v))
      else
        parts.push(k.to_s + ": " + show(v))
      end
    end
    parts.join(", ")
  end

  def show_cursor(cursor)
    parts = []
    cursor.each do |k, v|
      if k == "id" && v.is_a?(Integer)
        @cursor = v
        parts.push("id: " + (v == 0 ? "0" : "<cursor>"))
      else
        parts.push(k.to_s + ": " + show(v))
      end
    end
    "{" + parts.join(", ") + "}"
  end

  # Runs one command given in hex, and returns the line for its reply.
  def run(hex)
    command = BSON.decode([hex].pack("H*"))
    # A cursor id is an int64 whatever its size, which decoding loses.
    more = command["getMore"]
    command["getMore"] = BSON::Int64.new(more) if more.is_a?(Integer)
    return "encodes to other bytes than Mongoid's" if BSON.encode(command).unpack1("H*") != hex
    command["getMore"] = BSON::Int64.new(@cursor) if more.is_a?(Integer)
    show_reply(@database.command(command).first)
  rescue Mongo::Error::OperationFailure => e
    "OperationFailure code=" + e.code.to_s + " code_name=" + e.code_name.to_s
  end

  def replay(path)
    sent = 0
    File.read(path).split("\n").each do |line|
      step, name, hex = line.split(" ")
      label = step.to_s + " " + name.to_s
      if name == "-"
        puts step.to_s + ": nothing sent"
      elsif CENSUS_GAPS.key?(label)
        puts label + ": not replayed (" + CENSUS_GAPS[label].to_s + ")"
      else
        puts label + ": " + run(hex.to_s)
        sent += 1
      end
    end
    puts sent.to_s + " commands replayed, " + CENSUS_GAPS.length.to_s + " not"
  end
end
