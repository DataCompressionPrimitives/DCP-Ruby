# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"

module DCP
  module LossyNumericSupport
    F32_MAX = 3.4028234663852886e38
    LONG_MAX = (1 << 63) - 1
    LONG_MIN = -(1 << 63)
    LONG_MAX_AS_DOUBLE = 9_223_372_036_854_775_808.0
    INT_MAX = (1 << 31) - 1
    INT_MIN = -(1 << 31)
    INT_MAX_AS_FLOAT = 2_147_483_648.0

    module_function

    def to_f32(value)
      float_value = value.to_f
      return float_value if float_value.nan? || float_value.infinite?

      [float_value].pack("g").unpack1("g")
    rescue RangeError
      float_value.negative? ? -Float::INFINITY : Float::INFINITY
    end

    def java_round_double(value)
      float_value = value.to_f
      return 0 if float_value.nan?
      return LONG_MAX if float_value >= LONG_MAX_AS_DOUBLE
      return LONG_MIN if float_value <= -LONG_MAX_AS_DOUBLE

      floor = float_value.floor
      (float_value - floor) >= 0.5 ? floor + 1 : floor
    end

    def java_round_float(value)
      float_value = to_f32(value)
      return 0 if float_value.nan?
      return INT_MAX if float_value >= INT_MAX_AS_FLOAT
      return INT_MIN if float_value <= -INT_MAX_AS_FLOAT

      floor = float_value.floor
      (float_value - floor) >= 0.5 ? floor + 1 : floor
    end

    def java_min_f64(first, second)
      a = first.to_f
      b = second.to_f
      return Float::NAN if a.nan? || b.nan?
      if a.zero? && b.zero?
        return -0.0 if negative_zero?(a) || negative_zero?(b)

        return 0.0
      end
      a < b ? a : b
    end

    def java_max_f64(first, second)
      a = first.to_f
      b = second.to_f
      return Float::NAN if a.nan? || b.nan?
      if a.zero? && b.zero?
        return 0.0 if positive_zero?(a) || positive_zero?(b)

        return -0.0
      end
      a > b ? a : b
    end

    def java_max_f32(first, second)
      a = to_f32(first)
      b = to_f32(second)
      return Float::NAN if a.nan? || b.nan?
      if a.zero? && b.zero?
        return 0.0 if positive_zero?(a) || positive_zero?(b)

        return -0.0
      end
      a > b ? a : b
    end

    def java_exp(value)
      Math.exp(value.to_f)
    rescue RangeError
      Float::INFINITY
    end

    def java_pow(base, exponent)
      result = base.to_f**exponent
      result
    rescue RangeError
      Float::INFINITY
    end

    def to_int32(value)
      low = value & Constants::MASK_32
      low >= (1 << 31) ? low - (1 << 32) : low
    end

    def to_signed_64(value)
      low = value & Constants::MASK_64
      low >= (1 << 63) ? low - (1 << 64) : low
    end

    def to_unsigned_64(value)
      value & Constants::MASK_64
    end

    def double_raw_bits(value)
      [value.to_f].pack("G").unpack1("Q>")
    end

    def bits_to_double(bits)
      [bits & Constants::MASK_64].pack("Q>").unpack1("G")
    end

    def float_raw_bits(value)
      rounded = to_f32(value)
      unsigned = [rounded].pack("g").unpack1("L>")
      unsigned >= (1 << 31) ? unsigned - (1 << 32) : unsigned
    rescue RangeError
      negative = rounded.negative?
      negative ? -0x80000000 : 0x7F800000
    end

    def negative_zero?(value)
      value.zero? && (1.0 / value) == -Float::INFINITY
    end

    def positive_zero?(value)
      value.zero? && (1.0 / value) == Float::INFINITY
    end
  end
end
