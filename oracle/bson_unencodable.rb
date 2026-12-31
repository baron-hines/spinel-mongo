# The twin of test/bson_unencodable_test.rb, with the bson gem.
require "bson"
require_relative "../test/support/bson_unencodable"

bson_unencodable_cases.each do |pair|
  begin
    puts pair[0] + ": " + pair[1].to_bson.to_s.unpack1("H*")
  rescue EncodingError
    puts pair[0] + ": EncodingError"
  rescue ArgumentError
    puts pair[0] + ": ArgumentError"
  end
end
