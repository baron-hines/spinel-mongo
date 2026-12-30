# What the Decimal128 test and its oracle twin both run. Each defines
# BSON.encode and BSON.decode, with a decoded Decimal128 left as one. The
# lists aren't frozen: the Spinel CI pins doesn't compile this file if
# they are.

DECIMAL_STRINGS = [
  # zeros
  "0", "-0", "+0", "0.0", "-0.00", "000", "0E+3", "0E-6176", "0E-6177", "-0E-9999", "0E+6111",
  "0E+6112", "-0E+99999999999999999999",
  # specials
  "NaN", "nan", "-NaN", "sNaN", "-SNaN", "Infinity", "+Infinity", "-Infinity", "inf", "-INF", "NaN\n",
  # plain, signed and scientific
  "1", "-1", "+1.5", ".5", "-.5", "5.", "1.50", "0012.340", "0.1234567890123456789012345678901234",
  "1E3", "1e3", "1E+3", "1.2E-3", "12E-0003", "1E00000000000000000002", "1000000", "0.000001",
  "0.0000001", "1.0E-7", "12345E-10", "7\n",
  # around each 32-bit word of the coefficient
  "4294967295", "4294967296", "18446744073709551615", "18446744073709551616", "-9223372036854775808",
  "79228162514264337593543950335", "79228162514264337593543950336",
  # 34 digits, and more where the rest are zeros
  "9999999999999999999999999999999999", "-9.999999999999999999999999999999999E-6143",
  "1000000000000000000000000000000000", "10000000000000000000000000000000000",
  "123456789012345678901234567890123400000", "1.0000000000000000000000000000000000",
  # the exponent's limits
  "9.999999999999999999999999999999999E+6144", "1E+6111", "1E+6112", "1E+6144", "12E+6143", "1E-6176",
  "10E-6177", "1000E-6179", "1.0E-6176",
  # out of range
  "1E+6145", "12E+6144", "1E-6177", "15E-6177", "1E+99999999999999999999", "-1E-99999999999999999999",
  # too many digits
  "12345678901234567890123456789012345", "1.23456789012345678901234567890123450",
  # not numbers
  "", " 1", "1 ", "abc", "1.2.3", "--1", "+-1", ".", "-", "E5", "1E", "1E+", "1E5.0", "0x10", "1_000",
  "+NaN", "Infinit", "1\n\n", "１"
]

# Bytes no String gives: a coefficient past 34 digits, the second form,
# which reads as zero, and specials with other bits set.
DECIMAL_BYTES = [
  "ffffffffffffffffffffffffffff4130", "ffffffffffffffffffffffffffffc130",
  "00000000000000000000000000001060", "0100000000000000000000000000106c",
  "010000000000000000000000000010ec", "ffffffffffffffffffffffffffff5f77",
  "0100000000000000000000000000007c", "123456000000000000000000000000fe",
  "01000000000000000000000000000078", "010000000000000000000000000000f8"
]

# Without NaN, the infinities and -0, which the BigDecimal of the Spinel CI
# pins can't hold. test/bson_values_test.rb has those.
DECIMAL_BIGS = [
  "0", "1", "1.50", "-1234.5678", "100", "1E+10", "-1E-10",
  "9999999999999999999999999999999999", "1E+6111", "1E+6112", "1E-6177",
  "12345678901234567890123456789012345"
]

def decimal_hex(value)
  BSON.encode({ "v" => value }).unpack1("H*")
rescue BSON::Error => e
  e.class.to_s + ": " + e.message
end

def decimal_read(hex)
  # The length, the type, the key "v", the value and the document's end.
  v = BSON.decode(["18000000137600" + hex + "00"].pack("H*"))["v"]
  v.is_a?(BSON::Decimal128) ? v.to_s : "?" + v.class.to_s
end

def decimal_string_line(string)
  d = BSON::Decimal128.new(string)
  hex = decimal_hex(d)
  hex + " " + d.to_s + " read back " + decimal_read(hex[14, 32].to_s)
rescue BSON::Error => e
  e.class.to_s + ": " + e.message
end

def decimal_big_line(string)
  d = BSON::Decimal128.new(BigDecimal(string))
  decimal_hex(d) + " " + d.to_s
rescue BSON::Error => e
  e.class.to_s + ": " + e.message
end

def decimal_flow
  puts "-- from strings"
  DECIMAL_STRINGS.each { |s| puts s.inspect + " " + decimal_string_line(s) }

  puts "-- from bytes"
  DECIMAL_BYTES.each { |hex| puts hex + " " + decimal_read(hex) }

  puts "-- from BigDecimal, as a Decimal128 and in a document"
  DECIMAL_BIGS.each do |s|
    puts s + " " + decimal_big_line(s)
    puts "  document " + decimal_hex(BigDecimal(s))
  end

  puts "-- to BigDecimal"
  ["0", "1.50", "-12E+3", "1E-6176"].each do |s|
    puts s + " " + BSON::Decimal128.new(s).to_big_decimal.to_s + " " + BSON::Decimal128.new(s).to_d.to_s
  end

  puts "-- equality"
  one = BSON::Decimal128.new("1.0")
  puts "same " + (one == BSON::Decimal128.from_string("1.0")).to_s
  puts "other exponent " + (one == BSON::Decimal128.new("1.00")).to_s
  puts "NaN " + (BSON::Decimal128.new("NaN") == BSON::Decimal128.new("NaN")).to_s
  puts "eql " + one.eql?(BSON::Decimal128.new("1.0")).to_s
  puts "hash " + (one.hash == BSON::Decimal128.new("1.0").hash).to_s
  puts "a String " + (one == "1.0").to_s
  puts one.inspect

  puts "-- in a document"
  doc = { "price" => BSON::Decimal128.new("57"), "list" => [BSON::Decimal128.new("-0.01"), 1], "n" => 2 }
  bytes = BSON.encode(doc)
  puts bytes.unpack1("H*")
  puts "roundtrip " + (BSON.encode(BSON.decode(bytes)) == bytes).to_s

  begin
    BSON::Decimal128.new(5)
  rescue BSON::Error => e
    puts "from an Integer " + e.class.to_s + ": " + e.message
  end
  begin
    BSON.decode(["1000000013760001020304050607080900"].pack("H*"))
    puts "cut short: no error"
  rescue RangeError => e
    puts "cut short " + e.class.to_s
  end
end
