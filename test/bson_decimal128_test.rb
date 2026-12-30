# BSON::Decimal128 from Strings, bytes and BigDecimals: the bytes, the
# strings and the errors. The snapshot is checked against the bson gem by
# oracle/bson_decimal128.rb.
require "bson"
require "bigdecimal"
require_relative "support/bson_decimals"

decimal_flow
