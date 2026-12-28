# Checks that the tables in test/mongoid/README.md list exactly what
# test/mongoid/census.txt holds: every command, option, operator and
# BSON type, and nothing that isn't there. Reads the BSON bytes itself,
# so it sees int32 and int64 apart. Needs no gem.
TYPES = { 1 => "double", 2 => "string", 3 => "document", 4 => "array", 7 => "ObjectId", 8 => "boolean",
          9 => "UTC datetime", 10 => "null", 16 => "int32", 18 => "int64", 19 => "Decimal128" }.freeze
FIXED = { 1 => 8, 7 => 12, 8 => 1, 9 => 8, 10 => 0, 16 => 4, 18 => 8, 19 => 16 }.freeze
STATEMENTS = %w[updates deletes indexes].freeze

@found = { "Commands" => {}, "Options" => {}, "Operators" => {}, "BSON types" => {} }

def found(section, name)
  @found[section][name] = true
end

# Walks one document; path is the keys above it.
def walk(bytes, pos, path)
  stop = pos + bytes.byteslice(pos, 4).unpack1("l<") - 1
  pos += 4
  while pos < stop
    type = bytes.getbyte(pos)
    zero = bytes.index("\x00".b, pos + 1)
    key = bytes.byteslice(pos + 1, zero - pos - 1)
    pos = zero + 1
    found("BSON types", TYPES.fetch(type))
    if path.length == 1
      found("Options", "#{path[0]}.#{key}") unless key == path[0]
    elsif path.length == 3 && STATEMENTS.include?(path[1])
      found("Options", "#{path[1]}.#{key}")
    end
    found("Operators", key) if key.start_with?("$")
    found("Operators", ".$.") if key.include?(".$.")
    if [3, 4].include?(type)
      walk(bytes, pos, path + [key])
      pos += bytes.byteslice(pos, 4).unpack1("l<")
    else
      pos += type == 2 ? 4 + bytes.byteslice(pos, 4).unpack1("l<") : FIXED.fetch(type)
    end
  end
end

File.foreach("test/mongoid/census.txt") do |line|
  _step, name, hex = line.split(" ")
  next if name == "-"
  found("Commands", name)
  walk([hex].pack("H*"), 0, [name])
end

listed = Hash.new { |h, k| h[k] = [] }
section = nil
File.foreach("test/mongoid/README.md") do |line|
  section = line[3..].strip if line.start_with?("## ")
  listed[section] << Regexp.last_match(1) if line =~ /\A\| `([^`]+)` \|/
end

bad = 0
@found.each do |name, items|
  (items.keys - listed[name]).each { |i| bad += 1; puts "#{name}: #{i} is in the census, not in the README" }
  (listed[name] - items.keys).each { |i| bad += 1; puts "#{name}: #{i} is in the README, not in the census" }
end
exit(bad == 0 ? 0 : 1)
