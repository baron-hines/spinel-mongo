# BSON::Decimal128: IEEE 754-2008 decimal floating point, a sign, up to
# 34 digits and a power of ten. It keeps the 16 bytes BSON has for the
# value, little-endian, and works on them as four 32-bit words, since
# neither half of the 128 bits fits a signed 64-bit Integer.
#
# Nothing here requires "bigdecimal". A program that does so itself can
# pass a BigDecimal to new or put one in a document, and call
# to_big_decimal; one that doesn't isn't linked with the package.
module BSON
  class Decimal128
    EXPONENT_OFFSET = 6176
    MIN_EXPONENT = -6176
    MAX_EXPONENT = 6111
    MAX_DIGITS_OF_PRECISION = 34

    # The top word's bits: the sign, then what marks the special values.
    SIGN_BIT = 0x80000000
    INFINITY_BITS = 0x78000000
    NAN_BITS = 0x7c000000
    SIGNALING_BIT = 0x02000000
    WIDE_BITS = 0x60000000

    # From a String such as "12.50", "-1E+3", "NaN" or "-Infinity", or a
    # BigDecimal. from_data passes bytes already in BSON's form instead.
    def initialize(object, data = nil)
      if !data.nil?
        @data = data.b
      elsif object.is_a?(String)
        @data = Decimal128.parse(object)
      elsif defined?(BigDecimal) && object.is_a?(BigDecimal)
        @data = Decimal128.convert(object.to_s)
      else
        raise BSON::Error::InvalidDecimal128Argument,
              "A Decimal128 can only be created from a String or BigDecimal."
      end
    end

    def self.from_string(string)
      new(string)
    end

    def self.from_data(data)
      new("", data)
    end

    # The 16 bytes as BSON has them.
    def data
      @data
    end

    # By bytes, as in the gem: 1.0 and 1.00 are different values, and NaN
    # equals itself.
    def ==(other)
      other.is_a?(Decimal128) && other.data == @data
    end

    def eql?(other)
      self == other
    end

    def hash
      @data.hash
    end

    def inspect
      "BSON::Decimal128('" + to_s + "')"
    end

    def to_s
      words = @data.unpack("L<4")
      top = words[3]
      return "NaN" if top & NAN_BITS == NAN_BITS
      sign = top & SIGN_BIT == 0 ? "" : "-"
      return sign + "Infinity" if top & INFINITY_BITS == INFINITY_BITS
      if top & WIDE_BITS == WIDE_BITS
        # The second form, for coefficients of 2**113 and up. None is a
        # legal decimal128, and the standard reads them as zero.
        sign + Decimal128.format("0", ((top >> 15) & 0x3fff) - EXPONENT_OFFSET)
      else
        digits = Decimal128.digits_of(words[0], words[1], words[2], top & 0x1ffff)
        sign + Decimal128.format(digits, ((top >> 17) & 0x3fff) - EXPONENT_OFFSET)
      end
    end

    def to_big_decimal
      if defined?(BigDecimal)
        BigDecimal(to_s)
      else
        raise BSON::Error, "to_big_decimal needs require \"bigdecimal\""
      end
    end

    def to_d
      to_big_decimal
    end

    # A coefficient of four 32-bit words, lowest first, in decimal.
    def self.digits_of(a, b, c, d)
      out = ""
      while a != 0 || b != 0 || c != 0 || d != 0
        rest = d % 1000000000
        d = d / 1000000000
        n = rest * 4294967296 + c
        c = n / 1000000000
        n = (n % 1000000000) * 4294967296 + b
        b = n / 1000000000
        n = (n % 1000000000) * 4294967296 + a
        a = n / 1000000000
        out = (n % 1000000000).to_s.rjust(9, "0") + out
      end
      strip_zeros(out)
    end

    # Without its leading zeros, but for the last digit.
    def self.strip_zeros(digits)
      i = 0
      i += 1 while i < digits.bytesize - 1 && digits.getbyte(i) == 48
      digits.bytesize == 0 ? "0" : digits.byteslice(i, digits.bytesize - i)
    end

    # The decimal arithmetic spec's to-scientific-string.
    def self.format(digits, exponent)
      scientific = digits.length - 1 + exponent
      if exponent > 0 || scientific < -6
        head = digits.length > 1 ? digits[0] + "." + digits[1, digits.length - 1] : digits
        head + (exponent < 0 ? "E" : "E+") + scientific.to_s
      elsif exponent == 0
        digits
      elsif digits.length > -exponent
        point = digits.length + exponent
        digits[0, point] + "." + digits[point, digits.length - point]
      else
        "0." + "0" * -(exponent + digits.length) + digits
      end
    end

    # The bytes for a String, with the gem's rules: one trailing newline is
    # let through, and special names are read in any case.
    def self.parse(string)
      s = string.end_with?("\n") ? string[0, string.length - 1] : string
      name = s.downcase
      return special(NAN_BITS) if name == "nan"
      return special(NAN_BITS | SIGN_BIT) if name == "-nan"
      return special(NAN_BITS | SIGNALING_BIT) if name == "snan"
      return special(NAN_BITS | SIGNALING_BIT | SIGN_BIT) if name == "-snan"
      return special(INFINITY_BITS) if name == "inf" || name == "infinity" || name == "+inf" || name == "+infinity"
      return special(INFINITY_BITS | SIGN_BIT) if name == "-inf" || name == "-infinity"
      parse_number(s)
    end

    def self.special(top)
      [0, 0, 0, top].pack("L<4")
    end

    def self.digit?(byte)
      !byte.nil? && byte >= 48 && byte <= 57
    end

    # How many digits there are from position i on.
    def self.digit_run(s, i)
      n = 0
      n += 1 while digit?(s.getbyte(i + n))
      n
    end

    def self.parse_number(s)
      i = 0
      first = s.getbyte(0)
      negative = first == 45
      i = 1 if negative || first == 43
      whole = digit_run(s, i)
      digits = s.byteslice(i, whole).to_s
      i += whole
      fraction = 0
      if s.getbyte(i) == 46
        fraction = digit_run(s, i + 1)
        digits += s.byteslice(i + 1, fraction).to_s
        i += 1 + fraction
      end
      bad_string if whole + fraction == 0
      power = 0
      mark = s.getbyte(i)
      if mark == 69 || mark == 101
        i += 1
        sign = s.getbyte(i)
        i += 1 if sign == 43 || sign == 45
        n = digit_run(s, i)
        bad_string if n == 0
        # Far past any legal exponent the exact value makes no difference.
        shown = strip_zeros(s.byteslice(i, n).to_s)
        power = shown.bytesize > 9 ? 1000000000 : shown.to_i
        power = -power if sign == 45
        i += n
      end
      bad_string if i != s.bytesize
      fit(strip_zeros(digits), power - fraction, negative)
    end

    def self.bad_string
      raise BSON::Error::InvalidDecimal128String,
            "Invalid string format for creating a Decimal128 object."
    end

    # Moves zeros between the coefficient and the exponent where that
    # brings both into range without changing the value.
    def self.fit(digits, exponent, negative)
      if digits == "0"
        exponent = MIN_EXPONENT if exponent < MIN_EXPONENT
        exponent = MAX_EXPONENT if exponent > MAX_EXPONENT
      elsif exponent < MIN_EXPONENT
        drop = [MIN_EXPONENT - exponent, trailing_zeros(digits)].min
        digits = digits[0, digits.length - drop].to_s
        exponent += drop
      elsif digits.length > MAX_DIGITS_OF_PRECISION
        drop = [digits.length - MAX_DIGITS_OF_PRECISION, trailing_zeros(digits),
                MAX_EXPONENT - exponent].min
        if drop > 0
          digits = digits[0, digits.length - drop].to_s
          exponent += drop
        end
      elsif exponent > MAX_EXPONENT
        add = [exponent - MAX_EXPONENT, MAX_DIGITS_OF_PRECISION - digits.length].min
        digits += "0" * add
        exponent -= add
      end
      pack(digits, exponent, negative)
    end

    def self.trailing_zeros(digits)
      n = 0
      n += 1 while n < digits.bytesize && digits.getbyte(digits.bytesize - 1 - n) == 48
      n
    end

    def self.pack(digits, exponent, negative)
      if exponent < MIN_EXPONENT || exponent > MAX_EXPONENT
        raise BSON::Error::InvalidDecimal128Range,
              "Value out of range for Decimal128 representation."
      end
      if digits.length > MAX_DIGITS_OF_PRECISION
        raise BSON::Error::UnrepresentablePrecision,
              "The value contains too much precision for Decimal128 representation"
      end
      a = 0
      b = 0
      c = 0
      d = 0
      i = 0
      while i < digits.bytesize
        n = a * 10 + digits.getbyte(i).to_i - 48
        a = n & 0xffffffff
        n = b * 10 + (n >> 32)
        b = n & 0xffffffff
        n = c * 10 + (n >> 32)
        c = n & 0xffffffff
        d = d * 10 + (n >> 32)
        i += 1
      end
      top = d | ((exponent + EXPONENT_OFFSET) << 17)
      top |= SIGN_BIT if negative
      [a, b, c, top].pack("L<4")
    end

    # The bytes for a BigDecimal, from its to_s: "0.0", "0.125e2", "NaN".
    # That is the one form every Spinel release's bigdecimal package has.
    # Unlike a String's, its exponent isn't moved to fit, and zero's is 0.
    def self.convert(text)
      negative = text.start_with?("-")
      body = negative ? text.byteslice(1, text.bytesize - 1).to_s : text
      mark = body.index("e")
      return pack("0", 0, negative) if body == "0.0"
      return parse(text) if mark.nil?
      digits = body.byteslice(2, mark - 2).to_s
      exponent = body.byteslice(mark + 1, body.bytesize - mark - 1).to_s.to_i
      pack(digits, exponent - digits.length, negative)
    end
  end
end
