# Twin of test/bson_decimal128_test.rb through the bson gem.
require "bson"
require_relative "../test/support/bson_decimals"

def BSON.encode(document)
  document.to_bson.to_s
end

# The gem decodes a Decimal128 to a BigDecimal unless asked for BSON's own
# types.
def BSON.decode(bytes)
  BSON::Document.from_bson(BSON::ByteBuffer.new(bytes), mode: :bson)
end

decimal_flow
