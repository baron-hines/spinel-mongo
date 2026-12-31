# Text that isn't UTF-8 raises on encoding, as in the gem (checked by
# oracle/bson_unencodable.rb).
require "bson"
require_relative "support/bson_unencodable"

bson_unencodable_cases.each do |pair|
  begin
    puts pair[0] + ": " + BSON.encode(pair[1]).unpack1("H*")
  rescue EncodingError
    puts pair[0] + ": EncodingError"
  rescue ArgumentError
    puts pair[0] + ": ArgumentError"
  end
end
