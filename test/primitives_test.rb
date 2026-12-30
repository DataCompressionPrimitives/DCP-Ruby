# frozen_string_literal: true

require_relative "test_helper"

class PrimitivesTest < Minitest::Test
  include DCP

  LONG_MAX = (1 << 63) - 1
  LONG_MIN = -(1 << 63)
  INT_MAX = (1 << 31) - 1

  class InfiniteOnesStream < DCP::BitInputStream
    def read_bit
      DCP::Bit::TRUE
    end
  end

  def encode_bits(value, check_size: true)
    output = MockBitOutputStream.new
    value.write_to(output)
    bits = output.bit_string
    if check_size && value.respond_to?(:size_in_bits)
      assert_equal value.size_in_bits, bits.length, "#{value.class} size_in_bits mismatch"
    end
    bits
  end

  def assert_invalid(pattern = nil)
    error = assert_raises(InvalidArgumentError) { yield }
    assert_match(pattern, error.message) if pattern
    error
  end

  def test_entropy_util_digits_bits_and_maximums
    assert_equal 1, EntropyUtil.find_size_of_digits_to_hold(0, 2)
    assert_equal 1, EntropyUtil.find_size_of_digits_to_hold(1, 2)
    assert_equal 2, EntropyUtil.find_size_of_digits_to_hold(3, 2)
    assert_equal 3, EntropyUtil.find_size_of_digits_to_hold(4, 2)
    assert_equal 1, EntropyUtil.find_size_of_digits_to_hold(2, 3)
    assert_equal 2, EntropyUtil.find_size_of_digits_to_hold(8, 3)
    assert_equal 3, EntropyUtil.find_size_of_digits_to_hold(9, 3)
    assert_equal 1, EntropyUtil.find_size_of_digits_to_hold(9, 10)
    assert_equal 2, EntropyUtil.find_size_of_digits_to_hold(10, 10)
    assert_equal 3, EntropyUtil.find_size_of_digits_to_hold(100, 10)
    assert_invalid { EntropyUtil.find_size_of_digits_to_hold(10, 1) }
    assert_invalid { EntropyUtil.find_size_of_digits_to_hold(10, 0) }

    assert_equal 0, EntropyUtil.find_size_of_bits_to_hold(0)
    assert_equal 1, EntropyUtil.find_size_of_bits_to_hold(1)
    assert_equal 2, EntropyUtil.find_size_of_bits_to_hold(-1)
    assert_equal 2, EntropyUtil.find_size_of_bits_to_hold(2)
    assert_equal 15, EntropyUtil.find_size_of_bits_to_hold(32_767)
    assert_equal 17, EntropyUtil.find_size_of_bits_to_hold(-32_768)
    assert_equal 63, EntropyUtil.find_size_of_bits_to_hold(LONG_MAX)
    assert_equal 65, EntropyUtil.find_size_of_bits_to_hold(LONG_MIN)

    assert_equal 0, EntropyUtil.find_size_of_bits_to_hold_big(0)
    assert_equal 1, EntropyUtil.find_size_of_bits_to_hold_big(1)
    assert_equal 2, EntropyUtil.find_size_of_bits_to_hold_big(-1)
    assert_equal 2, EntropyUtil.find_size_of_bits_to_hold_big(2)
    assert_equal 8, EntropyUtil.find_size_of_bits_to_hold_big(255)
    assert_equal 9, EntropyUtil.find_size_of_bits_to_hold_big(-128)
    assert_equal 63, EntropyUtil.find_size_of_bits_to_hold_big(LONG_MAX)
    assert_equal 256, EntropyUtil.find_size_of_bits_to_hold_big((1 << 256) - 1)
    assert_equal 257, EntropyUtil.find_size_of_bits_to_hold_big(-((1 << 256) - 1))
    assert_equal 1024, EntropyUtil.find_size_of_bits_to_hold_big((1 << 1024) - 1)

    assert_equal 0, EntropyUtil.find_maximum_value_representible(0)
    assert_equal 1, EntropyUtil.find_maximum_value_representible(1)
    assert_equal 3, EntropyUtil.find_maximum_value_representible(2)
    assert_equal 255, EntropyUtil.find_maximum_value_representible(8)
    assert_equal (1 << 32) - 1, EntropyUtil.find_maximum_value_representible(32)
    assert_equal LONG_MAX, EntropyUtil.find_maximum_value_representible(63)
    assert_invalid { EntropyUtil.find_maximum_value_representible(-1) }
    assert_invalid { EntropyUtil.find_maximum_value_representible(64) }

    assert_equal 0, EntropyUtil.find_maximum_value_representible_big(0)
    assert_equal LONG_MAX, EntropyUtil.find_maximum_value_representible_big(63)
    assert_equal (1 << 64) - 1, EntropyUtil.find_maximum_value_representible_big(64)
    assert_equal (1 << 128) - 1, EntropyUtil.find_maximum_value_representible_big(128)
    assert_equal (1 << 1024) - 1, EntropyUtil.find_maximum_value_representible_big(1024)
    assert_invalid { EntropyUtil.find_maximum_value_representible_big(-1) }
  end

  def test_boolean_wire_roundtrip_equality_and_validation
    assert_equal false, Boolean.new.value
    assert_equal false, Boolean.new.bool
    assert Boolean.new(true).to_b
    refute Boolean.new(false).to_b
    assert_equal true, Boolean.new(Bit::TRUE).value
    assert_equal false, Boolean.new(Bit::FALSE).value
    assert_equal Boolean.new(true), Boolean.from_bit(Bit::TRUE)
    assert_equal true, Boolean.new(true).value
    assert_equal false, Boolean.new(false).value

    assert_equal "0", encode_bits(Boolean.new(false))
    assert_equal "1", encode_bits(Boolean.new(true))
    assert_equal false, Boolean.read_from(MockBitInputStream.new("0")).value
    assert_equal true, Boolean.read_from(MockBitInputStream.new("1")).value

    output = ByteArrayBitOutputStream.new
    Boolean.new(true).write_to(output)
    Boolean.new(false).write_to(output)
    Boolean.new(true).write_to(output)
    stream = ByteArrayBitInputStream.new(output.to_bytes)
    assert_equal Boolean.new(true), Boolean.read_from(stream)
    assert_equal Boolean.new(false), Boolean.read_from(stream)
    assert_equal Boolean.new(true), Boolean.read_from(stream)

    true_value = Boolean.new(true)
    false_value = Boolean.new(false)
    assert_equal Boolean.new(true), true_value
    assert(true_value == Bit::TRUE)
    assert(true_value == true)
    assert(true_value == "1")
    assert(true_value == 1)
    assert(true_value == 1.0)
    refute(true_value == false_value)
    assert(false_value == "0")
    assert(false_value == 0)
    refute(true_value == "2")
    refute(true_value == 2)
    refute(true_value == nil)
    refute(true_value == Object.new)
    assert_equal "true", true_value.to_s
    assert_equal "false", false_value.to_s
    assert_includes true_value.inspect, "Boolean"
    assert_equal true.hash, true_value.hash

    assert_invalid { Boolean.new(2) }
    assert_invalid { Boolean.new("1") }
  end

  def test_unsigned_integer_wire_roundtrip_boundaries_and_validation
    default = UnsignedInteger.new(4)
    assert_equal 0, default.value
    assert_equal 4, default.size_in_bits
    assert_equal 11, UnsignedInteger.new(11, 4).value
    assert_equal 4, UnsignedInteger.new(11, 4).size_in_bits
    assert_equal LONG_MAX, UnsignedInteger.new(LONG_MAX, 63).value
    assert_equal 0, UnsignedInteger.new(0, 0).value

    assert_equal "1", encode_bits(UnsignedInteger.new(1, 1))
    assert_equal "1101", encode_bits(UnsignedInteger.new(13, 4))
    assert_equal "1011", encode_bits(UnsignedInteger.new(11, 4))
    assert_equal "0" * 19, encode_bits(UnsignedInteger.new(0, 19))
    assert_equal "100", encode_bits(UnsignedInteger.new(4, 3))
    assert_equal "", encode_bits(UnsignedInteger.new(0, 0))

    assert_equal 11, UnsignedInteger.read_from(MockBitInputStream.new("1011"), 4).value
    assert_equal 3, UnsignedInteger.read_from(MockBitInputStream.new("011"), 3).value
    assert_equal 2, UnsignedInteger.read_from(MockBitInputStream.new("10"), 2).value
    assert_equal 0, UnsignedInteger.read_from(MockBitInputStream.new("0"), 1).value
    assert_equal 65_535, UnsignedInteger.read_from(MockBitInputStream.new("1" * 16), 16).value
    assert_equal 0, UnsignedInteger.read_from(MockBitInputStream.new(""), 0).value

    assert_equal [Bit::TRUE, Bit::FALSE, Bit::TRUE, Bit::TRUE],
                 UnsignedInteger.new(11, 4).to_a
    assert_equal [], UnsignedInteger.new(0, 0).to_a
    assert_equal 11, UnsignedInteger.from_bits([Bit::TRUE, Bit::FALSE, Bit::TRUE, Bit::TRUE], 4).value
    assert_equal 8, UnsignedInteger.from_bits([Bit::TRUE], 4).value
    assert_equal 1, UnsignedInteger.from_bits([Bit::TRUE, Bit::TRUE], 1).value

    output = ByteArrayBitOutputStream.new
    cases = [[3, 5], [12, 231], [16, 65_535], [63, LONG_MAX]]
    cases.each { |size, value| UnsignedInteger.new(value, size).write_to(output) }
    stream = ByteArrayBitInputStream.new(output.to_bytes)
    cases.each do |size, value|
      assert_equal value, UnsignedInteger.read_from(stream, size).value
    end

    first = UnsignedInteger.new(11, 4)
    assert_equal UnsignedInteger.new(11, 7), first
    assert(first == 11)
    assert(first == 11.0)
    refute(first == 12)
    refute(first == true)
    refute(first == "11")
    refute(first == nil)
    assert_equal "11", first.to_s
    assert_includes first.inspect, "UnsignedInteger"
    assert_equal 11.hash, first.hash

    assert_invalid { UnsignedInteger.new(19, 4) }
    assert_invalid { UnsignedInteger.new(-5, 4) }
    assert_invalid { UnsignedInteger.new(0, 64) }
    assert_invalid { UnsignedInteger.new(0, -1) }
    assert_invalid { UnsignedInteger.from_bits([], 64) }
    assert_invalid { UnsignedInteger.from_bits([], -1) }
    assert_invalid { UnsignedInteger.read_from(MockBitInputStream.new(""), 64) }
    assert_invalid { UnsignedInteger.read_from(MockBitInputStream.new(""), -1) }
  end

  def test_signed_integer_wire_roundtrip_boundaries_and_validation
    default = SignedInteger.new(4)
    assert_equal 0, default.value
    assert_equal 4, default.size_in_bits
    assert_equal 17, SignedInteger.new(17, 8).value
    assert_equal 8, SignedInteger.new(17, 8).size_in_bits

    assert_equal "00000", encode_bits(SignedInteger.new(0, 5))
    assert_equal "11101", encode_bits(SignedInteger.new(-13, 5))
    assert_equal "01011", encode_bits(SignedInteger.new(11, 5))
    assert_equal "1100", encode_bits(SignedInteger.new(-4, 4))
    assert_equal "10100", encode_bits(SignedInteger.new(-4, 5))
    assert_equal "00001", encode_bits(SignedInteger.new(1, 5))
    assert_equal "0", encode_bits(SignedInteger.new(0, 1))

    assert_equal 11, SignedInteger.read_from(MockBitInputStream.new("01011"), 5).value
    assert_equal 3, SignedInteger.read_from(MockBitInputStream.new("0011"), 4).value
    assert_equal 2, SignedInteger.read_from(MockBitInputStream.new("010"), 3).value
    assert_equal 0, SignedInteger.read_from(MockBitInputStream.new("00"), 2).value
    assert_equal 65_535, SignedInteger.read_from(MockBitInputStream.new("0" + "1" * 16), 17).value
    assert_equal(-11, SignedInteger.read_from(MockBitInputStream.new("11011"), 5).value)
    assert_equal(-3, SignedInteger.read_from(MockBitInputStream.new("1011"), 4).value)
    assert_equal(-2, SignedInteger.read_from(MockBitInputStream.new("110"), 3).value)
    assert_equal 0, SignedInteger.read_from(MockBitInputStream.new("10"), 2).value
    assert_equal(-65_535, SignedInteger.read_from(MockBitInputStream.new("1" + "1" * 16), 17).value)

    cases = [[2, 0], [3, -2], [5, -13], [8, 127], [8, -127], [64, LONG_MAX], [64, LONG_MIN + 1]]
    output = ByteArrayBitOutputStream.new
    cases.each { |size, value| SignedInteger.new(value, size).write_to(output) }
    stream = ByteArrayBitInputStream.new(output.to_bytes)
    cases.each do |size, value|
      decoded = SignedInteger.read_from(stream, size)
      assert_equal value, decoded.value
      assert_equal size, decoded.size_in_bits
    end

    first = SignedInteger.new(17, 8)
    assert_equal SignedInteger.new(17, 9), first
    assert(first == 17)
    assert(first == 17.0)
    refute(first == 18)
    refute(first == true)
    refute(first == "17")
    refute(first == nil)
    assert_equal "17", first.to_s
    assert_includes first.inspect, "SignedInteger"
    assert_equal 17, first.to_i
    assert_equal 17.hash, first.hash
    assert SignedInteger.new(-7, 4).is_negative
    assert SignedInteger.new(-7, 4).negative?

    assert_invalid { SignedInteger.new(19, 4) }
    assert_invalid { SignedInteger.new(LONG_MIN, 64) }
    assert_invalid { SignedInteger.new(0, 0) }
    assert_invalid { SignedInteger.read_from(MockBitInputStream.new(""), 0) }
    assert_invalid { SignedInteger.read_from(MockBitInputStream.new(""), 65) }
  end

  def test_decimal_formats_integrals_and_wire_vectors
    double_format = DecimalFormat::IEEE_754_DOUBLE_64
    assert_equal 1, double_format.sign_bits
    assert_equal 11, double_format.exponent_bits
    assert_equal 52, double_format.mantissa_bits
    assert_equal 1023, double_format.exponent_bias
    assert_equal 127, DecimalFormat::BFLOAT_16.exponent_bias
    assert_equal "BFLOAT_16 SignBits: 1 ExponentBits: 8, MantissaBits: 7",
                 DecimalFormat::BFLOAT_16.to_s

    default_integral = DecimalIntegral.new
    assert_equal DecimalIntegral.from_double(0.0), default_integral
    one = DecimalIntegral.from_double(1.0)
    refute one.is_negative
    assert_equal 1023, one.exponent_value
    assert_equal 0, one.mantissa_value
    neg_zero = DecimalIntegral.from_double(-0.0)
    assert neg_zero.is_negative
    assert_equal 0, neg_zero.exponent_value
    assert_equal 0, neg_zero.mantissa_value
    float_one = DecimalIntegral.from_float(1.0)
    assert_equal DecimalFormat::IEEE_754_FLOAT_32, float_one.format
    assert_equal 127, float_one.exponent_value
    assert_equal 0, float_one.mantissa_value
    half_bits = [0.5].pack("g").unpack1("L>")
    assert_equal DecimalIntegral.from_float(0.5),
                 DecimalIntegral.from_bits(half_bits, DecimalFormat::IEEE_754_FLOAT_32)
    assert_equal DecimalIntegral.new(true, 0, 0, double_format),
                 DecimalIntegral.from_long_bits(0x8000000000000000, double_format)
    assert_equal "Sign: - Exponent: 255 Mantissa: 1 Format: BFLOAT_16 SignBits: 1 " \
                 "ExponentBits: 8, MantissaBits: 7",
                 DecimalIntegral.new(true, 255, 1, DecimalFormat::BFLOAT_16).to_s
    assert_invalid { DecimalIntegral.from_bits(0, DecimalFormat::IEEE_754_QUADRUPLE_128) }

    e_bits = "0100000000000101101111110000101010001011000101000101011101101001"
    neg_e_bits = "1100000000000101101111110000101010001011000101000101011101101001"
    assert_equal e_bits, encode_bits(Decimal.new(Math::E))
    assert_equal neg_e_bits, encode_bits(Decimal.new(-Math::E))
    assert(Decimal.read_from(MockBitInputStream.new(e_bits)) == Math::E)
    assert(Decimal.read_from(MockBitInputStream.new(neg_e_bits)) == -Math::E)
    assert_equal Math::E, Decimal.read_from(MockBitInputStream.new(e_bits)).double_value

    doubles = [0.0, -0.0, 0.1, -0.1, Math::PI, -Math::PI, Math::E, Float::INFINITY,
               -Float::INFINITY, 1.7976931348623157e308, 5e-324]
    doubles.each do |value|
      encoded = Decimal.new(value)
      output = ByteArrayBitOutputStream.new
      encoded.write_to(output)
      decoded = Decimal.read_from(ByteArrayBitInputStream.new(output.to_bytes))
      assert(decoded == value, "roundtrip #{value}")
      assert_equal encoded.decimal_integral, decoded.decimal_integral
    end
    nan_encoded = Decimal.new(Float::NAN)
    output = ByteArrayBitOutputStream.new
    nan_encoded.write_to(output)
    nan_decoded = Decimal.read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert nan_decoded.double_value.nan?
    assert(nan_decoded == Float::NAN)
    refute(Decimal.new(-0.0) == Decimal.new(0.0))
    refute(Decimal.new(-0.0) == 0.0)
    assert(Decimal.new(0.0) == 0.0)

    bfloat_integral = DecimalIntegral.new(true, 255, 1, DecimalFormat::BFLOAT_16)
    bfloat_bits = "1111111110000001"
    assert_equal bfloat_bits, encode_bits(Decimal.new(bfloat_integral))
    decoded_bfloat = Decimal.read_from(MockBitInputStream.new(bfloat_bits),
                                       format: DecimalFormat::BFLOAT_16)
    assert_equal bfloat_integral, decoded_bfloat.decimal_integral
    assert_nil decoded_bfloat.value
    assert_equal bfloat_integral.to_s, decoded_bfloat.to_s
    assert_invalid(/double value/) { decoded_bfloat.double_value }

    half_integral = DecimalIntegral.new(true, 31, 1, DecimalFormat::IEEE_754_HALF_16)
    assert_equal "1111110000000001", encode_bits(Decimal.new(half_integral))
    decoded_half = Decimal.read_from(MockBitInputStream.new("1111110000000001"),
                                     format: DecimalFormat::IEEE_754_HALF_16)
    assert_equal half_integral, decoded_half.decimal_integral

    float32_decimal = Decimal.from_float(0.1)
    assert_equal DecimalFormat::IEEE_754_FLOAT_32, float32_decimal.format
    output = ByteArrayBitOutputStream.new
    float32_decimal.write_to(output)
    assert_equal 4, output.to_bytes.bytesize
    decoded_float32 = Decimal.read_from(ByteArrayBitInputStream.new(output.to_bytes),
                                        format: DecimalFormat::IEEE_754_FLOAT_32)
    assert_equal float32_decimal.decimal_integral, decoded_float32.decimal_integral
    expected_float32 = [0.1].pack("g").unpack1("g")
    assert_equal expected_float32, decoded_float32.double_value
    assert(decoded_float32 == expected_float32)

    assert_equal 0.0, Decimal.new.double_value
    assert(Decimal.new(DecimalIntegral.new(true, 255, 1, DecimalFormat::BFLOAT_16)) ==
           bfloat_integral)
    assert(Decimal.new(1) == 1.0)
    refute(Decimal.new(1.0) == true)
    refute(Decimal.new(1.0) == "1")
    assert_equal (-Math::E).to_s, Decimal.new(-Math::E).to_s
    assert_includes Decimal.new(1.0).inspect, "Decimal"
    assert_invalid { Decimal.new("x") }
    assert_invalid { Decimal.new(nil) }
    assert_invalid { Decimal.new(true) }
    assert_invalid do
      Decimal.read_from(MockBitInputStream.new("0" * 200),
                        format: DecimalFormat::IEEE_754_QUADRUPLE_128)
    end
    assert_invalid do
      encode_bits(Decimal.new(DecimalIntegral.new(true, 1, 1,
                                                 DecimalFormat::IEEE_754_QUADRUPLE_128)))
    end

    assert_equal 0.0, IntegralDecimal.new.value
    assert_nil IntegralDecimal.new(bfloat_integral).value
    assert_equal bfloat_integral.to_s, IntegralDecimal.new(bfloat_integral).to_s
    assert_equal 1.0, IntegralDecimal.new(one).value
    assert(IntegralDecimal.new(one) == 1.0)
    assert_equal IntegralDecimal.new(one), IntegralDecimal.new(one)
    refute(IntegralDecimal.new(one) == 2.0)
    assert_equal 1.0, IntegralDecimal.get_double_value(one)
    assert_equal 1.0, IntegralDecimal.get_float_value(float_one)
    assert_invalid { IntegralDecimal.get_double_value(float_one) }
    assert_invalid { IntegralDecimal.get_float_value(one) }
    assert_equal one.hash, IntegralDecimal.new(one).hash
  end

  def test_big_unsigned_integer_wire_roundtrip_and_validation
    assert_equal 0, BigUnsignedInteger.new(8).value
    assert_equal 8, BigUnsignedInteger.new(8).size_in_bits
    assert_equal 0, BigUnsignedInteger.new(0).size_in_bits
    assert_equal 255, BigUnsignedInteger.new(255, 8).value
    assert_equal "11111111", encode_bits(BigUnsignedInteger.new(255, 8))
    assert_equal 255, BigUnsignedInteger.read_from(MockBitInputStream.new("11111111"), 8).value
    assert_equal 0, BigUnsignedInteger.read_from(MockBitInputStream.new(""), 0).value
    assert_equal "0000", encode_bits(BigUnsignedInteger.new(0, 4))

    large = 123_456_789_012_345_678_901_234_567_890_123_456_789_012_345_678_901_234_567_890
    large_encoded = BigUnsignedInteger.new(large, 200)
    output = MockBitOutputStream.new
    large_encoded.write_to(output)
    assert_equal 200, output.bit_string.length
    assert_equal large,
                 BigUnsignedInteger.read_from(MockBitInputStream.new(output.bit_string), 200).value
    max64 = (1 << 64) - 1
    assert_equal "1" * 64, encode_bits(BigUnsignedInteger.new(max64, 64))
    assert_equal max64, BigUnsignedInteger.read_from(MockBitInputStream.new("1" * 64), 64).value

    unsigned = BigUnsignedInteger.new(17, 8)
    assert_equal BigUnsignedInteger.new(17, 5), unsigned
    assert(unsigned == 17)
    assert(unsigned == 17.0)
    refute(unsigned == 18)
    refute(unsigned == true)
    refute(unsigned == "17")
    refute(unsigned == nil)
    assert_equal "17", unsigned.to_s
    assert_equal 17, unsigned.to_i
    assert_equal 17.hash, unsigned.hash
    assert_includes unsigned.inspect, "BigUnsignedInteger"

    assert_invalid { BigUnsignedInteger.new(-1, 8) }
    assert_invalid { BigUnsignedInteger.new(256, 8) }
    assert_invalid { BigUnsignedInteger.new(0, -1) }
    assert_invalid { BigUnsignedInteger.new(nil, 8) }
    assert_invalid { BigUnsignedInteger.new(nil) }
    assert_invalid { BigUnsignedInteger.read_from(MockBitInputStream.new(""), -1) }
  end

  def test_big_integer_wire_roundtrip_and_validation
    assert_equal 0, BigInteger.new(8).value
    assert_equal 8, BigInteger.new(8).size_in_bits
    assert_equal 5, BigInteger.new(5, 8).value
    assert_equal "00000101", encode_bits(BigInteger.new(5, 8))
    assert_equal "10000101", encode_bits(BigInteger.new(-5, 8))
    assert_equal 5, BigInteger.read_from(MockBitInputStream.new("00000101"), 8).value
    assert_equal(-5, BigInteger.read_from(MockBitInputStream.new("10000101"), 8).value)
    assert_equal "0", encode_bits(BigInteger.new(0, 1))
    assert_equal 0, BigInteger.read_from(MockBitInputStream.new("0"), 1).value
    assert_equal "110000000", encode_bits(BigInteger.new(-128, 9))
    assert_equal(-128, BigInteger.read_from(MockBitInputStream.new("110000000"), 9).value)

    values = [0, 1, -1, 127, -127,
              123_456_789_012_345_678_901_234_567_890_123_456_789_012_345_678_901_234_567_890,
              -123_456_789_012_345_678_901_234_567_890_123_456_789_012_345_678_901_234_567_890]
    values.each do |value|
      size = value.abs.bit_length + 1
      output = MockBitOutputStream.new
      BigInteger.new(value, size).write_to(output)
      assert_equal size, output.bit_string.length
      decoded = BigInteger.read_from(MockBitInputStream.new(output.bit_string), size)
      assert_equal value, decoded.value
      assert_equal size, decoded.size_in_bits
    end

    signed = BigInteger.new(17, 8)
    assert_equal BigInteger.new(17, 9), signed
    assert(signed == 17)
    assert(signed == 17.0)
    refute(signed == 18)
    refute(signed == true)
    refute(signed == "17")
    refute(signed == nil)
    assert_equal "17", signed.to_s
    assert_equal 17, signed.to_i
    assert_equal 17.hash, signed.hash
    assert_includes signed.inspect, "BigInteger"

    assert_invalid { BigInteger.new(128, 8) }
    assert_invalid { BigInteger.new(-128, 8) }
    assert_invalid { BigInteger.new(0, 0) }
    assert_invalid { BigInteger.new(nil, 8) }
    assert_invalid { BigInteger.new(nil) }
    assert_invalid { BigInteger.read_from(MockBitInputStream.new(""), 0) }
  end

  def test_decimal_number_parsing_and_comparison
    cases = {
      "0" => [0, 0, "0"],
      "1" => [1, 0, "1"],
      "-1" => [-1, 0, "-1"],
      "+42" => [42, 0, "42"],
      "100" => [100, 0, "100"],
      "1E+2" => [1, -2, "100"],
      "123.456" => [123_456, 3, "123.456"],
      "-123.456" => [-123_456, 3, "-123.456"],
      "0.000001" => [1, 6, "0.000001"],
      "1.2300" => [12_300, 4, "1.2300"],
      "-12.50" => [-1250, 2, "-12.50"],
      "5." => [5, 0, "5"],
      ".5" => [5, 1, "0.5"],
      "1e-3" => [1, 3, "0.001"],
      " 2.5 " => [25, 1, "2.5"],
      "999999999999999999999999999999.000000000001" =>
        [999_999_999_999_999_999_999_999_999_999_000_000_000_001, 12,
         "999999999999999999999999999999.000000000001"]
    }
    cases.each do |text, (unscaled, scale, plain)|
      number = DecimalNumber.parse(text)
      assert_equal DecimalNumber.new(unscaled, scale), number
      assert_equal unscaled, number.unscaled_value
      assert_equal scale, number.scale
      assert_equal plain, number.to_plain_string
      assert_equal plain, number.to_s
    end

    assert_equal DecimalNumber.new(0, 0), DecimalNumber.zero
    assert_equal DecimalNumber.new(123_456, 3), DecimalNumber.from_decimal("123.456")
    assert_equal DecimalNumber.new(-1250, 2), DecimalNumber.from_decimal("-12.50")
    assert_equal DecimalNumber.new(1, -2), DecimalNumber.from_decimal("1E+2")

    number = DecimalNumber.new(123_456, 3)
    assert(number == DecimalNumber.new(123_456, 3))
    refute(number == DecimalNumber.new(1_234_560, 4))
    assert(DecimalNumber.new(1, 0) == 1)
    refute(DecimalNumber.new(10, 1) == 1)
    refute(number == "123.456")
    refute(number == true)
    assert_equal DecimalNumber.new(123_456, 3).hash, number.hash
    assert_includes number.inspect, "DecimalNumber"

    ["", "abc", ".", "1.2.3", "1e", "1e+", "1e2.3", "1 2", "-.e2"].each do |invalid|
      assert_invalid { DecimalNumber.parse(invalid) }
    end
    assert_invalid { DecimalNumber.new(0, 1 << 31) }
    assert_invalid { DecimalNumber.new(0, -(1 << 31) - 1) }
    assert_invalid { DecimalNumber.from_decimal(Float::NAN) }
    assert_invalid { DecimalNumber.from_decimal(Float::INFINITY) }
  end

  def test_big_decimal_wire_roundtrip_vectors_and_validation
    zero = BigDecimal.new(8, 8)
    assert_equal DecimalNumber.zero, zero.value
    assert_equal 8, zero.value_bits
    assert_equal 8, zero.scale_bits
    assert_equal 16, zero.size_in_bits
    assert_equal zero, BigDecimal.with_sizes(8, 8)
    assert_equal "0" * 16, encode_bits(zero)

    known_bits = "10000000000001001110001000000010"
    known = BigDecimal.new("-12.50", 24, 8)
    assert_equal known_bits, encode_bits(known)
    decoded = BigDecimal.read_from(MockBitInputStream.new(known_bits), 24, 8)
    assert_equal DecimalNumber.new(-1250, 2), decoded.value
    assert(decoded == DecimalNumber.new(-1250, 2))
    refute(decoded == DecimalNumber.new(-125, 1))
    assert_equal "-12.50", decoded.to_s

    values = ["0", "1", "-1", "123.456", "-123.456", "0.000001", "100", "1E+2",
              "999999999999999999999999999999.000000000001"]
    values.each do |text|
      number = DecimalNumber.parse(text)
      value_bits = number.unscaled_value.abs.bit_length + 1
      scale_bits = number.scale.abs.bit_length + 1
      encoded = BigDecimal.new(number, value_bits, scale_bits)
      output = MockBitOutputStream.new
      encoded.write_to(output)
      assert_equal encoded.size_in_bits, output.bit_string.length
      decoded_value = BigDecimal.read_from(MockBitInputStream.new(output.bit_string),
                                           value_bits, scale_bits)
      assert_equal number, decoded_value.value
      assert(decoded_value == number)
    end

    encoded_from_decimal = BigDecimal.new(DecimalNumber.parse("-12.50"), 24, 8)
    assert_equal known, encoded_from_decimal
    assert_equal BigDecimal.new("-12.50", 24, 8), encoded_from_decimal
    refute(encoded_from_decimal == nil)
    refute(encoded_from_decimal == "-12.50")
    refute(encoded_from_decimal == true)
    assert_equal known.hash, encoded_from_decimal.hash
    assert_includes encoded_from_decimal.inspect, "BigDecimal"

    assert_invalid { BigDecimal.new(DecimalNumber.parse("128"), 8, 8) }
    assert_invalid { BigDecimal.new(DecimalNumber.parse("1.23"), 8, 1) }
    assert_invalid { BigDecimal.new(0, 8) }
    assert_invalid { BigDecimal.new(8, 0) }
    assert_invalid { BigDecimal.new(nil, 8, 8) }
    assert_invalid { BigDecimal.new(nil, 8) }
    assert_invalid { BigDecimal.new(true, 8, 8) }
    assert_invalid { BigDecimal.read_from(MockBitInputStream.new(""), 0, 8) }
    assert_invalid { BigDecimal.read_from(MockBitInputStream.new(""), 8, 0) }

    big_output = ByteArrayBitOutputStream.new
    BigInteger.new(0, 8).write_to(big_output)
    BigInteger.new(1 << 32, 34).write_to(big_output)
    big_output.flush_bits
    assert_invalid do
      BigDecimal.read_from(ByteArrayBitInputStream.new(big_output.to_bytes), 8, 34)
    end
  end

  def test_var_unsigned_integer_wire_roundtrip_and_validation
    default = VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 8)
    assert_equal 231, default.value
    assert_equal 12, default.size_in_bits
    assert_equal 8, default.chunk_size_in_bits
    assert_equal 7, default.chunk_value_bits
    assert_equal UnsignedInteger.new(231, 12), default.unsigned_integer

    assert_equal "1000000000000111",
                 encode_bits(VarUnsignedInteger.new(UnsignedInteger.new(7, 12), 8),
                             check_size: false)
    assert_equal "1000000001011011",
                 encode_bits(VarUnsignedInteger.new(UnsignedInteger.new(91, 13), 8),
                             check_size: false)

    assert_equal 7, VarUnsignedInteger.read_from(MockBitInputStream.new("1000000000000111"), 12, 8).value
    assert_equal 7, VarUnsignedInteger.read_from(MockBitInputStream.new("00000111"), 12, 8).value
    assert_equal 7, VarUnsignedInteger.read_from(MockBitInputStream.new("00000111"), 18, 8).value
    assert_equal 7, VarUnsignedInteger.read_from(MockBitInputStream.new("1000000000000111"), 14, 8).value

    chunk_sizes = [8, 9, 10, 11, 13, 16]
    bit_sizes = [12, 14, 17, 24, 31, 40]
    chunk_sizes.each do |chunk_size|
      bit_sizes.each do |bits|
        next if chunk_size >= bits

        maximum = (1 << bits) - 1
        chunk_value_bits = chunk_size - 1
        remainder = bits % chunk_value_bits
        total_chunks = bits / chunk_value_bits + (remainder.zero? ? 0 : 1)
        [0, 1, maximum / 3, maximum].each do |value|
          encoded = VarUnsignedInteger.new(UnsignedInteger.new(value, bits), chunk_size)
          output = MockBitOutputStream.new
          encoded.write_to(output)
          assert_equal total_chunks * chunk_size, output.bit_string.length
          decoded = VarUnsignedInteger.read_from(MockBitInputStream.new(output.bit_string),
                                                 bits, chunk_size)
          assert_equal value, decoded.value
        end
      end
    end

    exact = VarUnsignedInteger.new(UnsignedInteger.new(91, 14), 8)
    exact_bits = encode_bits(exact, check_size: false)
    assert_equal 16, exact_bits.length
    assert_equal 91, VarUnsignedInteger.read_from(MockBitInputStream.new(exact_bits), 14, 8).value
    assert_invalid do
      VarUnsignedInteger.read_from(MockBitInputStream.new("1000000010000000"), 14, 8)
    end

    first = VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 8)
    assert_equal VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 8), first
    assert(first == 231)
    assert(first == 231.0)
    refute(first == 230)
    refute(first == true)
    refute(first == "231")
    refute(first == nil)
    assert_equal "231", first.to_s
    assert_equal 231, first.to_i
    assert_equal 231.hash, first.hash
    assert_includes first.inspect, "VarUnsignedInteger"

    assert_invalid { VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 1) }
    assert_invalid { VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 2) }
    assert_invalid { VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 7) }
    assert_invalid { VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 12) }
    assert_invalid { VarUnsignedInteger.new(UnsignedInteger.new(231, 12), 13) }
    assert_invalid { VarUnsignedInteger.read_from(MockBitInputStream.new(""), 12, 12) }
    assert_invalid { VarUnsignedInteger.read_from(MockBitInputStream.new(""), 12, 7) }
  end

  def test_base128_varint_wire_vectors_roundtrip_and_validation
    [0, 1, 127, 128, 300, 16_384, 0xFFFFFFFF, LONG_MAX].each do |value|
      output = ByteArrayBitOutputStream.new
      Base128Varint.write_unsigned(output, value)
      assert_equal value, Base128Varint.read_unsigned(ByteArrayBitInputStream.new(output.to_bytes))
    end

    known = ByteArrayBitOutputStream.new
    Base128Varint.write_unsigned(known, 300)
    assert_equal "\xAC\x02".b, known.to_bytes
    assert_equal 300, Base128Varint.read_unsigned(ByteArrayBitInputStream.new("\xAC\x02".b))
    assert_equal 0, Base128Varint.read_unsigned(ByteArrayBitInputStream.new("\x00".b))
    assert_equal 127, Base128Varint.read_unsigned(ByteArrayBitInputStream.new("\x7F".b))
    assert_equal 128, Base128Varint.read_unsigned(ByteArrayBitInputStream.new("\x80\x01".b))
    assert_equal(-1, Base128Varint.read_unsigned(ByteArrayBitInputStream.new(("\xFF" * 9 + "\x01").b)))

    [0, -1, 1, -2, 2, LONG_MIN, LONG_MAX, -1_234_567].each do |value|
      output = ByteArrayBitOutputStream.new
      Base128Varint.write_signed(output, value)
      assert_equal value, Base128Varint.read_signed(ByteArrayBitInputStream.new(output.to_bytes))
    end

    signed_zero = ByteArrayBitOutputStream.new
    Base128Varint.write_signed(signed_zero, 0)
    assert_equal "\x00".b, signed_zero.to_bytes
    signed_neg_one = ByteArrayBitOutputStream.new
    Base128Varint.write_signed(signed_neg_one, -1)
    assert_equal "\x01".b, signed_neg_one.to_bytes

    unsigned_object = Base128Varint.of_unsigned(300)
    assert_equal 300, unsigned_object.value
    refute unsigned_object.is_signed
    output = ByteArrayBitOutputStream.new
    unsigned_object.write_to(output)
    decoded = Base128Varint.of_unsigned(0).read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal 300, decoded.value
    refute decoded.is_signed

    signed_object = Base128Varint.of_signed(-42)
    assert_equal(-42, signed_object.value)
    assert signed_object.is_signed
    assert signed_object.signed?
    output = ByteArrayBitOutputStream.new
    signed_object.write_to(output)
    decoded_signed = Base128Varint.of_signed(0).read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal(-42, decoded_signed.value)
    assert decoded_signed.is_signed
    assert_equal Base128Varint.of_signed(-42), signed_object
    refute(signed_object == Base128Varint.of_unsigned(-42))
    assert(signed_object == -42)
    refute(signed_object == true)
    assert_equal "-42", signed_object.to_s
    assert_includes signed_object.inspect, "Base128Varint"
    assert_equal Base128Varint.of_signed(-42).hash, signed_object.hash

    assert_invalid do
      Base128Varint.read_unsigned(ByteArrayBitInputStream.new(("\x80" * 9 + "\x02").b))
    end
    assert_invalid do
      Base128Varint.read_unsigned(ByteArrayBitInputStream.new(("\x80" * 10).b))
    end
    assert_invalid { Base128Varint.write_unsigned(nil, 1) }
    assert_invalid { Base128Varint.read_unsigned(nil) }
    assert_invalid { Base128Varint.write_signed(nil, 1) }
    assert_invalid { Base128Varint.read_signed(nil) }
  end

  def test_codec_support_unsigned_and_fixed_width_helpers
    output = MockBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(output, 5, 8)
    BitStreamCodecSupport.write_unsigned(output, LONG_MAX, 64)
    BitStreamCodecSupport.write_unsigned(output, 7, 63)
    BitStreamCodecSupport.write_unsigned(output, 9, 65)
    BitStreamCodecSupport.write_unsigned(output, (1 << 64) + 5, 65)
    input_stream = MockBitInputStream.new(output.bit_string)
    assert_equal 5, BitStreamCodecSupport.read_unsigned(input_stream, 8)
    assert_equal LONG_MAX, BitStreamCodecSupport.read_unsigned(input_stream, 64)
    assert_equal 7, BitStreamCodecSupport.read_unsigned(input_stream, 63)
    assert_equal 9, BitStreamCodecSupport.read_unsigned(input_stream, 65)
    assert_equal 5, BitStreamCodecSupport.read_unsigned(input_stream, 65)

    zero_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(zero_out, 0, 0)
    assert_equal "", zero_out.bit_string
    assert_equal 0, BitStreamCodecSupport.read_unsigned(MockBitInputStream.new(""), 0)

    negative_64 = MockBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(negative_64, -1, 64)
    assert_equal "1" * 64, negative_64.bit_string
    assert_equal(-1, BitStreamCodecSupport.read_unsigned(MockBitInputStream.new("1" * 64), 64))

    assert_invalid { BitStreamCodecSupport.write_unsigned(MockBitOutputStream.new, 256, 8) }
    assert_invalid { BitStreamCodecSupport.write_unsigned(MockBitOutputStream.new, -1, 8) }
    assert_invalid { BitStreamCodecSupport.write_unsigned(MockBitOutputStream.new, 0, -1) }
    assert_invalid { BitStreamCodecSupport.read_unsigned(MockBitInputStream.new(""), -1) }

    single_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_fixed_width(single_out, 11, 4)
    assert_equal "1011", single_out.bit_string
    empty_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_fixed_width(empty_out, 5, 0)
    assert_equal "", empty_out.bit_string

    sequence_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_fixed_width(sequence_out, [1, 2, 3], 4)
    assert_equal "000100100011", sequence_out.bit_string
    sequence_input = MockBitInputStream.new("000100100011")
    assert_equal [1, 2, 3], BitStreamCodecSupport.read_fixed_width(sequence_input, 3, 4)
    assert_equal 11, BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new("1011"), 4)
    assert_equal 0, BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(""), 0)

    offset_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_fixed_width(offset_out, [9, 1, 2, 3, 9], 4, 1, 3)
    assert_equal "000100100011", offset_out.bit_string
    target = [0, 0, 0, 0]
    result = BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new("000100100011"),
                                                    target, 4, 1, 2)
    assert_nil result
    assert_equal [0, 1, 2, 0], target

    wide_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_fixed_width(wide_out, [LONG_MAX, -1], 64)
    wide_input = MockBitInputStream.new(wide_out.bit_string)
    assert_equal [LONG_MAX, -1], BitStreamCodecSupport.read_fixed_width(wide_input, 2, 64)
    wide_target = [0, 0]
    assert_nil BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(wide_out.bit_string),
                                                      wide_target, 64)
    assert_equal [LONG_MAX, -1], wide_target

    [-1, 65].each do |bad_width|
      assert_invalid { BitStreamCodecSupport.write_fixed_width(MockBitOutputStream.new, 1, bad_width) }
      assert_invalid { BitStreamCodecSupport.write_fixed_width(MockBitOutputStream.new, [1], bad_width) }
      assert_invalid { BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(""), 1, bad_width) }
      assert_invalid { BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(""), [0], bad_width) }
    end
    assert_invalid { BitStreamCodecSupport.write_fixed_width(MockBitOutputStream.new, nil, 4) }
    assert_invalid { BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(""), nil, 4) }
    assert_invalid { BitStreamCodecSupport.write_fixed_width(MockBitOutputStream.new, [1], 4, -1, 1) }
    assert_invalid { BitStreamCodecSupport.write_fixed_width(MockBitOutputStream.new, [1], 4, 0, 2) }
    assert_invalid { BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(""), -1, 4) }
    assert_invalid { BitStreamCodecSupport.read_fixed_width(MockBitInputStream.new(""), [0], 4, 1, 1) }
  end

  def test_codec_support_signed_int_double_doubles_and_bytes_helpers
    output = MockBitOutputStream.new
    BitStreamCodecSupport.write_signed(output, -7, 8)
    assert_equal "10000111", output.bit_string
    assert_equal(-7, BitStreamCodecSupport.read_signed(MockBitInputStream.new("10000111"), 8))
    assert_equal 3, BitStreamCodecSupport.read_signed(MockBitInputStream.new("00000011"), 8)

    output = MockBitOutputStream.new
    int_values = [-12_345, 12_345, 0, INT_MAX, -INT_MAX]
    int_values.each { |value| BitStreamCodecSupport.write_int(output, value) }
    input_stream = MockBitInputStream.new(output.bit_string)
    int_values.each { |value| assert_equal value, BitStreamCodecSupport.read_int(input_stream) }
    assert_invalid { BitStreamCodecSupport.write_int(MockBitOutputStream.new, 1 << 31) }
    assert_invalid { BitStreamCodecSupport.write_int(MockBitOutputStream.new, -(1 << 31)) }
    assert_invalid { BitStreamCodecSupport.write_signed(MockBitOutputStream.new, 2, 2) }
    assert_invalid { BitStreamCodecSupport.read_signed(MockBitInputStream.new(""), 0) }

    doubles = [0.0, -0.0, 3.5, -2.25, Math::PI, Float::INFINITY, -Float::INFINITY,
               1.7976931348623157e308, 5e-324]
    doubles.each do |double_value|
      output = MockBitOutputStream.new
      BitStreamCodecSupport.write_double(output, double_value)
      expected = [double_value].pack("G").unpack1("Q>").to_s(2).rjust(64, "0")
      assert_equal expected, output.bit_string
      decoded_double = BitStreamCodecSupport.read_double(MockBitInputStream.new(output.bit_string))
      assert_equal [double_value].pack("G"), [decoded_double].pack("G")
    end
    nan_output = MockBitOutputStream.new
    BitStreamCodecSupport.write_double(nan_output, Float::NAN)
    assert BitStreamCodecSupport.read_double(MockBitInputStream.new(nan_output.bit_string)).nan?

    combined = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(combined, -12_345)
    BitStreamCodecSupport.write_double(combined, 3.5)
    BitStreamCodecSupport.write_doubles(combined, [1.0, -2.0, 0.25])
    BitStreamCodecSupport.write_little_endian(combined, 0x0102030405060708, 8)
    raw = combined.to_bytes
    assert_equal 48, raw.bytesize
    stream = ByteArrayBitInputStream.new(raw)
    assert_equal(-12_345, BitStreamCodecSupport.read_int(stream))
    assert_equal 3.5, BitStreamCodecSupport.read_double(stream)
    assert_equal [1.0, -2.0, 0.25], BitStreamCodecSupport.read_doubles(stream)
    assert_equal 0x0102030405060708, BitStreamCodecSupport.read_little_endian(stream, 8)

    assert_invalid { BitStreamCodecSupport.write_doubles(MockBitOutputStream.new, nil) }
    negative_count = MockBitOutputStream.new
    BitStreamCodecSupport.write_int(negative_count, -1)
    assert_invalid do
      BitStreamCodecSupport.read_doubles(MockBitInputStream.new(negative_count.bit_string))
    end

    bytes_out = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_bytes(bytes_out, "\x01\x02\xFF".b)
    assert_equal "\x01\x02\xFF".b, bytes_out.to_bytes
    assert_equal "\x01\x02\xFF".b,
                 BitStreamCodecSupport.read_bytes(ByteArrayBitInputStream.new("\x01\x02\xFF".b), 3)
    assert_invalid { BitStreamCodecSupport.read_bytes(MockBitInputStream.new(""), -1) }
    assert_invalid { BitStreamCodecSupport.write_bytes(ByteArrayBitOutputStream.new, nil) }

    little_out = MockBitOutputStream.new
    BitStreamCodecSupport.write_little_endian(little_out, 0x0102030405060708, 8)
    little_bits = "\x08\x07\x06\x05\x04\x03\x02\x01".b.bytes.map do |byte|
      byte.to_s(2).rjust(8, "0")
    end.join
    assert_equal little_bits, little_out.bit_string
    assert_equal 0x0102030405060708,
                 BitStreamCodecSupport.read_little_endian(MockBitInputStream.new(little_out.bit_string), 8)
    assert_equal 0, BitStreamCodecSupport.read_little_endian(MockBitInputStream.new(""), 0)
    neg_bytes = MockBitOutputStream.new
    BitStreamCodecSupport.write_little_endian(neg_bytes, -1, 8)
    assert_equal(-1, BitStreamCodecSupport.read_little_endian(MockBitInputStream.new(neg_bytes.bit_string), 8))
    four_bytes = MockBitOutputStream.new
    BitStreamCodecSupport.write_little_endian(four_bytes, 0x04030201, 4)
    assert_equal 0x04030201,
                 BitStreamCodecSupport.read_little_endian(MockBitInputStream.new(four_bytes.bit_string), 4)
    [-1, 9].each do |bad_count|
      assert_invalid { BitStreamCodecSupport.write_little_endian(MockBitOutputStream.new, 1, bad_count) }
      assert_invalid { BitStreamCodecSupport.read_little_endian(MockBitInputStream.new(""), bad_count) }
    end
    assert_invalid { BitStreamCodecSupport.write_little_endian(nil, 1, 1) }
    assert_invalid { BitStreamCodecSupport.read_little_endian(nil, 1) }

    assert_equal 5, BitStreamCodecSupport.checked_int_length(5, "Test")
    assert_equal 0, BitStreamCodecSupport.checked_int_length(0, "Test")
    assert_equal INT_MAX, BitStreamCodecSupport.checked_int_length(INT_MAX, "Test")
    assert_invalid { BitStreamCodecSupport.checked_int_length(nil, "Test") }
    assert_invalid { BitStreamCodecSupport.checked_int_length(-1, "Test") }
    assert_invalid { BitStreamCodecSupport.checked_int_length(INT_MAX + 1, "Test") }
  end

  def test_unary_integer_known_vectors_roundtrip_and_limits
    { 0 => "0", 1 => "10", 2 => "110", 4 => "11110", 10 => ("1" * 10 + "0") }.each do |value, bits|
      encoded = UnaryInteger.new(value)
      assert_equal value, encoded.value
      assert_equal value + 1, encoded.size_in_bits
      assert_equal value + 1, UnaryInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = UnaryInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal UnaryInteger.new(value), decoded
      refute_equal UnaryInteger.new(value + 1), decoded
      refute(decoded == "0")
      assert_equal value.hash, decoded.hash
      assert_equal value.to_s, decoded.to_s
      assert_includes decoded.inspect, "UnaryInteger"
    end

    (0...100).each do |value|
      bits = encode_bits(UnaryInteger.new(value))
      assert_equal value, UnaryInteger.read_from(MockBitInputStream.new(bits)).value
    end

    maximum = UnaryInteger::MAXIMUM_REASONABLE_VALUE
    assert_equal maximum + 1, UnaryInteger.new(maximum).size_in_bits
    assert_invalid(/Unary value exceeds reasonable limit/) { UnaryInteger.new(maximum + 1) }
    assert_invalid(/Unary value exceeds reasonable limit/) { UnaryInteger.size_in_bits_for_value(maximum + 1) }
    error = assert_invalid { UnaryInteger.new(-1) }
    assert_equal "Unsigned numbers cannot be negative. Value: -1", error.message
    assert_invalid(/Unary value exceeds reasonable limit/) do
      UnaryInteger.read_from(InfiniteOnesStream.new)
    end
  end

  def test_golomb_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, 3, "00"], [1, 3, "010"], [2, 3, "011"], [3, 3, "100"], [4, 3, "1010"],
      [5, 3, "1011"], [0, 4, "000"], [1, 4, "001"], [3, 4, "011"], [4, 4, "1000"],
      [12, 4, "111000"], [0, 1, "0"], [5, 1, "111110"]
    ]
    vectors.each do |value, parameter, bits|
      encoded = GolombInteger.new(value, parameter)
      assert_equal value, encoded.value
      assert_equal parameter, encoded.parameter
      assert_equal bits.length, GolombInteger.size_in_bits_for_value(value, parameter)
      assert_equal bits, encode_bits(encoded)
      decoded = GolombInteger.read_from(MockBitInputStream.new(bits), parameter)
      assert_equal value, decoded.value
      assert_equal parameter, decoded.parameter
      assert(decoded == value)
      assert_equal GolombInteger.new(value, parameter), decoded
      assert_equal value.to_s, decoded.to_s
      assert_includes decoded.inspect, "GolombInteger"
    end

    [1, 2, 3, 4, 5, 7, 8, 13, 32, 100].each do |parameter|
      (0...250).each do |value|
        bits = encode_bits(GolombInteger.new(value, parameter))
        decoded = GolombInteger.read_from(MockBitInputStream.new(bits), parameter)
        assert_equal value, decoded.value
        assert_equal parameter, decoded.parameter
      end
    end

    max_bits = encode_bits(GolombInteger.new(LONG_MAX, LONG_MAX))
    assert_equal LONG_MAX, GolombInteger.read_from(MockBitInputStream.new(max_bits), LONG_MAX).value
    large_divisor = (1 << 62) + 1
    cutoff = (1 << 62) - 1
    [0, cutoff - 1, cutoff, large_divisor - 1].each do |value|
      bits = encode_bits(GolombInteger.new(value, large_divisor))
      assert_equal value, GolombInteger.read_from(MockBitInputStream.new(bits), large_divisor).value
    end

    error = assert_invalid { GolombInteger.new(-1, 1) }
    assert_equal "Unsigned numbers cannot be negative. Value: -1", error.message
    assert_invalid(/Golomb parameter m must be >= 1/) { GolombInteger.new(0, 0) }
    assert_invalid(/Golomb parameter m must be >= 1/) { GolombInteger.size_in_bits_for_value(0, 0) }
    assert_invalid(/Golomb parameter m must be >= 1/) { GolombInteger.read_from(MockBitInputStream.new("0"), 0) }
    assert_invalid(/Value cannot be greater than Maximum/) { GolombInteger.new(LONG_MAX + 1, 1) }
    assert_invalid(/Decoded value out of range/) do
      GolombInteger.read_from(MockBitInputStream.new("110" + "0" * 62), LONG_MAX)
    end
  end

  def test_gamma_golomb_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, 3, "10"], [1, 3, "110"], [2, 3, "111"], [3, 3, "0100"], [4, 3, "01010"],
      [5, 3, "01011"], [0, 1, "1"], [3, 1, "00100"]
    ]
    vectors.each do |value, parameter, bits|
      encoded = GammaGolombInteger.new(value, parameter)
      assert_equal value, encoded.value
      assert_equal parameter, encoded.parameter
      assert_equal bits.length, GammaGolombInteger.size_in_bits_for_value(value, parameter)
      assert_equal bits, encode_bits(encoded)
      decoded = GammaGolombInteger.read_from(MockBitInputStream.new(bits), parameter)
      assert_equal value, decoded.value
      assert_equal parameter, decoded.parameter
      assert(decoded == value)
      assert_equal GammaGolombInteger.new(value, parameter), decoded
    end

    [1, 2, 3, 4, 5, 7, 8, 13, 32, 100].each do |parameter|
      (0...200).each do |value|
        bits = encode_bits(GammaGolombInteger.new(value, parameter))
        assert_equal value, GammaGolombInteger.read_from(MockBitInputStream.new(bits), parameter).value
      end
    end

    max_bits = encode_bits(GammaGolombInteger.new(LONG_MAX, LONG_MAX))
    assert_equal LONG_MAX, GammaGolombInteger.read_from(MockBitInputStream.new(max_bits), LONG_MAX).value

    assert_invalid(/Gamma-Golomb parameter m must be >= 1/) { GammaGolombInteger.new(0, 0) }
    assert_invalid(/Gamma-Golomb parameter m must be >= 1/) { GammaGolombInteger.size_in_bits_for_value(0, 0) }
    assert_invalid(/Gamma-Golomb parameter m must be >= 1/) do
      GammaGolombInteger.read_from(MockBitInputStream.new("1"), 0)
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { GammaGolombInteger.new(-1, 1) }
    assert_invalid { GammaGolombInteger.new(LONG_MAX + 1, 1) }
  end

  def test_exponential_golomb_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, 0, "1"], [1, 0, "010"], [2, 0, "011"], [0, 1, "10"], [1, 1, "11"],
      [2, 1, "0100"], [3, 1, "0101"], [4, 1, "0110"], [6, 1, "001000"], [7, 1, "001001"]
    ]
    vectors.each do |value, parameter, bits|
      encoded = ExponentialGolombInteger.new(value, parameter)
      assert_equal value, encoded.value
      assert_equal parameter, encoded.parameter
      assert_equal bits.length, ExponentialGolombInteger.size_in_bits_for_value(value, parameter)
      assert_equal bits, encode_bits(encoded)
      decoded = ExponentialGolombInteger.read_from(MockBitInputStream.new(bits), parameter)
      assert_equal value, decoded.value
      assert_equal parameter, decoded.parameter
      assert(decoded == value)
      assert_equal ExponentialGolombInteger.new(value, parameter), decoded
    end

    (0...8).each do |parameter|
      (0...150).each do |value|
        bits = encode_bits(ExponentialGolombInteger.new(value, parameter))
        assert_equal encode_bits(GammaGolombInteger.new(value, 1 << parameter)), bits
        assert_equal value, ExponentialGolombInteger.read_from(MockBitInputStream.new(bits), parameter).value
      end
    end

    [62, 63].each do |parameter|
      bits = encode_bits(ExponentialGolombInteger.new(LONG_MAX, parameter))
      assert_equal LONG_MAX, ExponentialGolombInteger.read_from(MockBitInputStream.new(bits), parameter).value
    end

    assert_invalid(/Exponential-Golomb order k must be in range 0-63/) { ExponentialGolombInteger.new(0, -1) }
    assert_invalid(/Exponential-Golomb order k must be in range 0-63/) { ExponentialGolombInteger.new(0, 64) }
    assert_invalid(/Exponential-Golomb order k must be in range 0-63/) do
      ExponentialGolombInteger.size_in_bits_for_value(0, 64)
    end
    assert_invalid(/Exponential-Golomb order k must be in range 0-63/) do
      ExponentialGolombInteger.read_from(MockBitInputStream.new("1"), 64)
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { ExponentialGolombInteger.new(-1, 0) }
    assert_invalid(/Exponential-Golomb decoded value out of range/) do
      ExponentialGolombInteger.read_from(MockBitInputStream.new("010" + "0" * 63), 63)
    end
    assert_invalid(/Exponential-Golomb decoded value out of range/) do
      ExponentialGolombInteger.read_from(MockBitInputStream.new("011" + "0" * 62), 62)
    end
  end

  def test_rice_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, 0, "0"], [1, 0, "10"], [2, 0, "110"], [0, 2, "000"], [1, 2, "001"],
      [2, 2, "010"], [3, 2, "011"], [4, 2, "1000"], [5, 2, "1001"], [8, 2, "11000"]
    ]
    vectors.each do |value, parameter, bits|
      encoded = RiceInteger.new(value, parameter)
      assert_equal value, encoded.value
      assert_equal parameter, encoded.parameter
      assert_equal bits.length, RiceInteger.size_in_bits_for_value(value, parameter)
      assert_equal bits, encode_bits(encoded)
      decoded = RiceInteger.read_from(MockBitInputStream.new(bits), parameter)
      assert_equal value, decoded.value
      assert_equal parameter, decoded.parameter
      assert(decoded == value)
      assert_equal RiceInteger.new(value, parameter), decoded
    end

    [0, 1, 2, 3, 4, 7, 13].each do |parameter|
      (0...150).each do |value|
        bits = encode_bits(RiceInteger.new(value, parameter))
        assert_equal encode_bits(GolombInteger.new(value, 1 << parameter)), bits
        assert_equal value, RiceInteger.read_from(MockBitInputStream.new(bits), parameter).value
      end
    end

    bits_62 = encode_bits(RiceInteger.new(LONG_MAX, 62))
    assert_equal LONG_MAX, RiceInteger.read_from(MockBitInputStream.new(bits_62), 62).value
    bits_63 = encode_bits(RiceInteger.new(LONG_MAX, 63))
    assert_equal LONG_MAX, RiceInteger.read_from(MockBitInputStream.new(bits_63), 63).value

    assert_invalid(/Rice parameter k must be in range 0-63/) { RiceInteger.new(0, -1) }
    assert_invalid(/Rice parameter k must be in range 0-63/) { RiceInteger.new(0, 64) }
    assert_invalid(/Rice parameter k must be in range 0-63/) { RiceInteger.size_in_bits_for_value(0, 64) }
    assert_invalid(/Rice parameter k must be in range 0-63/) { RiceInteger.read_from(MockBitInputStream.new("0"), 64) }
    assert_invalid(/Unsigned numbers cannot be negative/) { RiceInteger.new(-1, 0) }
    assert_invalid(/Rice decoded value out of range/) do
      RiceInteger.read_from(MockBitInputStream.new("10" + "0" * 63), 63)
    end
    assert_invalid(/Rice decoded value out of range/) do
      RiceInteger.read_from(MockBitInputStream.new("110" + "0" * 62), 62)
    end
  end

  def test_adaptive_rice_integer_sequence_roundtrip_and_validation
    values = [0, 1, 2, 7, 8, 0, 0]
    expected_next_k = [0, 0, 0, 1, 1, 0, 0]
    expected_codes = ["1", "010", "011", "0001000", "001010", "10", "1"]
    output = MockBitOutputStream.new
    k = 0
    values.each_with_index do |value, index|
      encoded = AdaptiveRiceInteger.new(value, k)
      assert_equal expected_codes[index], encode_bits(encoded)
      assert_equal value, encoded.value
      assert_equal k, encoded.parameter
      encoded.write_to(output)
      k = encoded.next_parameter
      assert_equal expected_next_k[index], k
    end
    expected_stream = expected_codes.join
    assert_equal expected_stream, output.bit_string

    input_stream = MockBitInputStream.new(expected_stream)
    decode_k = 0
    values.each_with_index do |value, index|
      decoded = AdaptiveRiceInteger.read_from(input_stream, decode_k)
      assert_equal value, decoded.value
      assert_equal decode_k, decoded.parameter
      assert_equal expected_next_k[index], decoded.next_parameter
      decode_k = decoded.next_parameter
    end

    sequence = [0, 1, 2, 3, 7, 8, 15, 16, 100, 1000, 0, 0, 0, 1, 5, 50_000, 7, 7, 7, 0]
    stream = MockBitOutputStream.new
    total_size = 0
    k = 3
    sequence.each do |value|
      encoded = AdaptiveRiceInteger.new(value, k)
      encoded.write_to(stream)
      total_size += encoded.size_in_bits
      k = encoded.next_parameter
    end
    assert_equal total_size, stream.bit_string.length
    input_stream = MockBitInputStream.new(stream.bit_string)
    decode_k = 3
    sequence.each do |value|
      decoded = AdaptiveRiceInteger.read_from(input_stream, decode_k)
      assert_equal value, decoded.value
      decode_k = decoded.next_parameter
    end

    bits_62 = encode_bits(AdaptiveRiceInteger.new(LONG_MAX, 62))
    assert_equal LONG_MAX, AdaptiveRiceInteger.read_from(MockBitInputStream.new(bits_62), 62).value
    bits_63 = encode_bits(AdaptiveRiceInteger.new(LONG_MAX, 63))
    assert_equal LONG_MAX, AdaptiveRiceInteger.read_from(MockBitInputStream.new(bits_63), 63).value

    assert_equal 0, AdaptiveRiceInteger.new(0, 0).next_parameter
    assert_equal 62, AdaptiveRiceInteger.new(0, 63).next_parameter
    assert_equal 1, AdaptiveRiceInteger.new(7, 0).next_parameter
    assert_equal 60, AdaptiveRiceInteger.new(7 << 60, 60).next_parameter
    assert_equal 2, AdaptiveRiceInteger.new(5, 3).next_parameter
    assert_equal AdaptiveRiceInteger.new(5, 3).size_in_bits,
                 AdaptiveRiceInteger.size_in_bits_for_value(5, 3)

    assert_invalid(/Adaptive Rice parameter k must be in range 0-63/) { AdaptiveRiceInteger.new(0, -1) }
    assert_invalid(/Adaptive Rice parameter k must be in range 0-63/) { AdaptiveRiceInteger.new(0, 64) }
    assert_invalid(/Adaptive Rice parameter k must be in range 0-63/) do
      AdaptiveRiceInteger.size_in_bits_for_value(0, 64)
    end
    assert_invalid(/Adaptive Rice parameter k must be in range 0-63/) do
      AdaptiveRiceInteger.read_from(MockBitInputStream.new("1"), 64)
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { AdaptiveRiceInteger.new(-1, 0) }
    assert_invalid(/Adaptive Rice decoded value out of range/) do
      AdaptiveRiceInteger.read_from(MockBitInputStream.new("010" + "0" * 63), 63)
    end
    assert_invalid(/Adaptive Rice decoded value out of range/) do
      AdaptiveRiceInteger.read_from(MockBitInputStream.new("011" + "0" * 62), 62)
    end
  end

  def test_elias_gamma_integer_known_vectors_roundtrip_and_validation
    vectors = {
      0 => "1", 1 => "010", 2 => "011", 3 => "00100", 4 => "00101", 5 => "00110",
      6 => "00111", 7 => "0001000", 8 => "0001001", 15 => "000010000"
    }
    vectors.each do |value, bits|
      encoded = EliasGammaInteger.new(value)
      assert_equal value, encoded.value
      assert_equal bits.length, EliasGammaInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = EliasGammaInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal EliasGammaInteger.new(value), decoded
    end

    (0...500).each do |value|
      bits = encode_bits(EliasGammaInteger.new(value))
      assert_equal value, EliasGammaInteger.read_from(MockBitInputStream.new(bits)).value
    end

    max_bits = encode_bits(EliasGammaInteger.new(LONG_MAX))
    assert_equal 127, max_bits.length
    assert_equal "0" * 63 + "1" + "0" * 63, max_bits
    assert_equal LONG_MAX, EliasGammaInteger.read_from(MockBitInputStream.new(max_bits)).value

    assert_invalid(/Elias Gamma value out of range/) do
      EliasGammaInteger.read_from(MockBitInputStream.new("0" * 64 + "1"))
    end
    assert_invalid(/Elias Gamma value out of range/) do
      EliasGammaInteger.read_from(MockBitInputStream.new("0" * 63 + "1" + "1" + "0" * 62))
    end
    error = assert_invalid { EliasGammaInteger.new(-1) }
    assert_equal "Unsigned numbers cannot be negative. Value: -1", error.message
    assert_invalid(/Value cannot be greater than Maximum/) { EliasGammaInteger.new(LONG_MAX + 1) }
    assert_invalid { EliasGammaInteger.size_in_bits_for_value(-1) }
  end

  def test_elias_delta_integer_known_vectors_roundtrip_and_validation
    vectors = {
      0 => "1", 1 => "0100", 2 => "0101", 3 => "01100", 4 => "01101",
      5 => "01110", 6 => "01111", 7 => "00100000", 8 => "00100001"
    }
    vectors.each do |value, bits|
      encoded = EliasDeltaInteger.new(value)
      assert_equal value, encoded.value
      assert_equal bits.length, EliasDeltaInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = EliasDeltaInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal EliasDeltaInteger.new(value), decoded
    end

    (0...500).each do |value|
      bits = encode_bits(EliasDeltaInteger.new(value))
      assert_equal value, EliasDeltaInteger.read_from(MockBitInputStream.new(bits)).value
    end

    max_bits = encode_bits(EliasDeltaInteger.new(LONG_MAX))
    assert_equal LONG_MAX, EliasDeltaInteger.read_from(MockBitInputStream.new(max_bits)).value

    assert_invalid(/Elias Delta value out of range/) do
      gamma_63_output = MockBitOutputStream.new
      EliasGammaInteger.new(63).write_to(gamma_63_output)
      EliasDeltaInteger.read_from(MockBitInputStream.new(gamma_63_output.bit_string + "1" + "0" * 62))
    end
    assert_invalid(/Elias Delta value out of range/) do
      gamma_64_output = MockBitOutputStream.new
      EliasGammaInteger.new(64).write_to(gamma_64_output)
      EliasDeltaInteger.read_from(MockBitInputStream.new(gamma_64_output.bit_string))
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { EliasDeltaInteger.new(-1) }
    assert_invalid(/Value cannot be greater than Maximum/) { EliasDeltaInteger.new(LONG_MAX + 1) }
    assert_invalid { EliasDeltaInteger.size_in_bits_for_value(-1) }
  end

  def test_elias_omega_integer_known_vectors_roundtrip_and_validation
    vectors = {
      0 => "0", 1 => "100", 2 => "110", 3 => "101000", 4 => "101010",
      5 => "101100", 6 => "101110", 7 => "1110000", 8 => "1110010"
    }
    vectors.each do |value, bits|
      encoded = EliasOmegaInteger.new(value)
      assert_equal value, encoded.value
      assert_equal bits.length, EliasOmegaInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = EliasOmegaInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal EliasOmegaInteger.new(value), decoded
    end

    (0...500).each do |value|
      bits = encode_bits(EliasOmegaInteger.new(value))
      assert_equal value, EliasOmegaInteger.read_from(MockBitInputStream.new(bits)).value
    end

    max_bits = encode_bits(EliasOmegaInteger.new(LONG_MAX))
    assert_equal 76, max_bits.length
    assert_equal LONG_MAX, EliasOmegaInteger.read_from(MockBitInputStream.new(max_bits)).value

    assert_invalid(/Elias Omega value out of range/) do
      EliasOmegaInteger.read_from(MockBitInputStream.new("1" * 30))
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { EliasOmegaInteger.new(-1) }
    assert_invalid(/Value cannot be greater than Maximum/) { EliasOmegaInteger.new(LONG_MAX + 1) }
    assert_invalid { EliasOmegaInteger.size_in_bits_for_value(-1) }
  end

  def test_fibonacci_integer_known_vectors_roundtrip_and_validation
    vectors = {
      0 => "11", 1 => "011", 2 => "0011", 3 => "1011", 4 => "00011",
      5 => "10011", 6 => "01011", 7 => "000011", 8 => "100011"
    }
    vectors.each do |value, bits|
      encoded = FibonacciInteger.new(value)
      assert_equal value, encoded.value
      assert_equal bits.length, FibonacciInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = FibonacciInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal FibonacciInteger.new(value), decoded
    end

    (0...1000).each do |value|
      bits = encode_bits(FibonacciInteger.new(value))
      assert_equal value, FibonacciInteger.read_from(MockBitInputStream.new(bits)).value
    end

    max_bits = encode_bits(FibonacciInteger.new(LONG_MAX))
    assert_equal LONG_MAX, FibonacciInteger.read_from(MockBitInputStream.new(max_bits)).value

    assert_invalid(/Fibonacci value out of range/) do
      FibonacciInteger.read_from(MockBitInputStream.new("0" * 200 + "11"))
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { FibonacciInteger.new(-1) }
    assert_invalid(/Value cannot be greater than Maximum/) { FibonacciInteger.new(LONG_MAX + 1) }
    assert_invalid { FibonacciInteger.size_in_bits_for_value(-1) }
  end

  def test_boldi_vigna_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, 2, "10"], [1, 2, "110"], [2, 2, "111"], [3, 2, "01000"], [4, 2, "01001"],
      [5, 2, "01010"], [6, 2, "01011"], [7, 2, "011000"], [8, 2, "011001"],
      [0, 3, "100"], [1, 3, "1010"], [2, 3, "1011"], [3, 3, "1100"]
    ]
    vectors.each do |value, parameter, bits|
      encoded = BoldiVignaInteger.new(value, parameter)
      assert_equal value, encoded.value
      assert_equal parameter, encoded.parameter
      assert_equal bits.length, BoldiVignaInteger.size_in_bits_for_value(value, parameter)
      assert_equal bits, encode_bits(encoded)
      decoded = BoldiVignaInteger.read_from(MockBitInputStream.new(bits), parameter)
      assert_equal value, decoded.value
      assert_equal parameter, decoded.parameter
      assert(decoded == value)
      assert_equal BoldiVignaInteger.new(value, parameter), decoded
    end

    (0...150).each do |value|
      assert_equal encode_bits(EliasGammaInteger.new(value)),
                   encode_bits(BoldiVignaInteger.new(value, 1))
    end

    (1..15).each do |parameter|
      (0...80).each do |value|
        bits = encode_bits(BoldiVignaInteger.new(value, parameter))
        decoded = BoldiVignaInteger.read_from(MockBitInputStream.new(bits), parameter)
        assert_equal value, decoded.value
        assert_equal parameter, decoded.parameter
      end
      max_bits = encode_bits(BoldiVignaInteger.new(LONG_MAX, parameter))
      assert_equal LONG_MAX,
                   BoldiVignaInteger.read_from(MockBitInputStream.new(max_bits), parameter).value
    end

    assert_invalid(/Unsigned numbers cannot be negative/) { BoldiVignaInteger.new(-1, 2) }
    assert_invalid(/Boldi-Vigna parameter k must be in range 1-15/) { BoldiVignaInteger.new(0, 0) }
    assert_invalid(/Boldi-Vigna parameter k must be in range 1-15/) { BoldiVignaInteger.new(0, 16) }
    assert_invalid(/Boldi-Vigna parameter k must be in range 1-15/) do
      BoldiVignaInteger.size_in_bits_for_value(0, 16)
    end
    assert_invalid(/Boldi-Vigna parameter k must be in range 1-15/) do
      BoldiVignaInteger.read_from(MockBitInputStream.new("10"), 0)
    end
    assert_invalid { BoldiVignaInteger.new(LONG_MAX + 1, 2) }
  end

  def test_comma_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, 2, "11"], [1, 2, "0111"], [2, 2, "1011"], [3, 2, "010011"],
      [4, 2, "010111"], [8, 2, "101011"], [9, 2, "01000011"], [64, 2, "1001000111"],
      [0, 1, "1"], [1, 1, "01"], [2, 1, "001"], [0, 8, "11111111"],
      [1, 8, "0000000111111111"]
    ]
    vectors.each do |value, chunk_size, bits|
      encoded = CommaInteger.new(value, chunk_size)
      assert_equal value, encoded.value
      assert_equal chunk_size, encoded.chunk_size_in_bits
      assert_equal bits.length, CommaInteger.size_in_bits_for_value(value, chunk_size)
      assert_equal bits, encode_bits(encoded)
      decoded = CommaInteger.read_from(MockBitInputStream.new(bits), chunk_size)
      assert_equal value, decoded.value
      assert_equal chunk_size, decoded.chunk_size_in_bits
      assert(decoded == value)
      assert_equal CommaInteger.new(value, chunk_size), decoded
    end

    [1, 2, 3, 4, 8, 16, 32, 63].each do |chunk_size|
      (0...120).each do |value|
        bits = encode_bits(CommaInteger.new(value, chunk_size))
        assert_equal value, CommaInteger.read_from(MockBitInputStream.new(bits), chunk_size).value
      end
    end

    [2, 3, 8, 32, 63].each do |chunk_size|
      bits = encode_bits(CommaInteger.new(LONG_MAX, chunk_size))
      assert_equal LONG_MAX, CommaInteger.read_from(MockBitInputStream.new(bits), chunk_size).value
    end
    assert_equal LONG_MAX + 1, CommaInteger.size_in_bits_for_value(LONG_MAX, 1)
    assert_equal 0, CommaInteger.new.value
    assert_equal 2, CommaInteger.new.chunk_size_in_bits

    assert_invalid(/Chunk size must be in range 1-63/) { CommaInteger.new(0, 0) }
    assert_invalid(/Chunk size must be in range 1-63/) { CommaInteger.new(0, 64) }
    assert_invalid(/Chunk size must be in range 1-63/) { CommaInteger.size_in_bits_for_value(0, 64) }
    assert_invalid(/Chunk size must be in range 1-63/) { CommaInteger.read_from(MockBitInputStream.new("1"), 0) }
    assert_invalid(/Unsigned numbers cannot be negative/) { CommaInteger.new(-1, 2) }
    assert_invalid(/Comma decoded value out of range/) do
      CommaInteger.read_from(MockBitInputStream.new("10" * 45 + "11"), 2)
    end
  end

  def test_escape_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, [3, 7], "000"], [6, [3, 7], "110"], [7, [3, 7], "1110000000"],
      [8, [3, 7], "1110000001"], [134, [3, 7], "1111111111"], [0, [1], "0"],
      [1, [1, 1, 1], "10"], [3, [1, 1, 1], "111"]
    ]
    vectors.each do |value, block_bits, bits|
      encoded = EscapeInteger.new(value, block_bits)
      assert_equal value, encoded.value
      assert_equal block_bits, encoded.block_bits
      assert_equal bits.length, EscapeInteger.size_in_bits_for_value(value, block_bits)
      assert_equal bits, encode_bits(encoded)
      decoded = EscapeInteger.read_from(MockBitInputStream.new(bits), block_bits)
      assert_equal value, decoded.value
      assert_equal block_bits, decoded.block_bits
      assert(decoded == value)
      assert_equal EscapeInteger.new(value, block_bits), decoded
    end

    assert_equal "1110000000", encode_bits(EscapeInteger.new(7, 3, 7))
    assert_equal encode_bits(EscapeInteger.new(7, [3, 7])),
                 encode_bits(EscapeInteger.new(value: 7, block_bits: [3, 7]))
    assert_equal 7, EscapeInteger.read_from(MockBitInputStream.new("1110000000"), 3, 7).value

    (0..134).each do |value|
      bits = encode_bits(EscapeInteger.new(value, 3, 7))
      assert_equal value, EscapeInteger.read_from(MockBitInputStream.new(bits), [3, 7]).value
    end
    (0..299).each do |value|
      bits = encode_bits(EscapeInteger.new(value, 8, 8, 32))
      assert_equal value, EscapeInteger.read_from(MockBitInputStream.new(bits), [8, 8, 32]).value
    end

    max_bits = encode_bits(EscapeInteger.new(LONG_MAX, 63, 63))
    assert_equal LONG_MAX, EscapeInteger.read_from(MockBitInputStream.new(max_bits), [63, 63]).value

    assert_invalid(/Value too large for configured Escape blocks/) do
      EscapeInteger.new(135, 3, 7).write_to(MockBitOutputStream.new)
    end
    assert_invalid(/Value too large for configured Escape blocks/) do
      EscapeInteger.new(135, 3, 7).size_in_bits
    end
    assert_invalid(/Value too large for configured Escape blocks/) do
      EscapeInteger.size_in_bits_for_value(135, 3, 7)
    end
    assert_invalid(/Block width must be in range 1-63/) { EscapeInteger.new(0, 0) }
    assert_invalid(/Block width must be in range 1-63/) { EscapeInteger.new(0, 64) }
    assert_invalid(/At least one block width is required/) { EscapeInteger.new(0) }
    assert_invalid(/At least one block width is required/) do
      EscapeInteger.read_from(MockBitInputStream.new("0"))
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { EscapeInteger.new(-1, 3) }
    assert_invalid(/Value cannot be greater than Maximum/) { EscapeInteger.new(LONG_MAX + 1, 3) }
  end

  def test_even_rodeh_integer_known_vectors_roundtrip_and_validation
    vectors = {
      0 => "000", 1 => "001", 2 => "010", 3 => "011", 4 => "1000", 5 => "1010",
      6 => "1100", 7 => "1110", 8 => "10010000", 9 => "10010010", 16 => "101100000"
    }
    vectors.each do |value, bits|
      encoded = EvenRodehInteger.new(value)
      assert_equal value, encoded.value
      assert_equal bits.length, EvenRodehInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = EvenRodehInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal EvenRodehInteger.new(value), decoded
    end

    (0...1000).each do |value|
      bits = encode_bits(EvenRodehInteger.new(value))
      assert_equal value, EvenRodehInteger.read_from(MockBitInputStream.new(bits)).value
    end

    max_bits = encode_bits(EvenRodehInteger.new(LONG_MAX))
    assert_equal LONG_MAX, EvenRodehInteger.read_from(MockBitInputStream.new(max_bits)).value

    assert_invalid(/Even-Rodeh value out of range/) do
      EvenRodehInteger.read_from(MockBitInputStream.new("111" + "1" + "111111" + "1"))
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { EvenRodehInteger.new(-1) }
    assert_invalid(/Value cannot be greater than Maximum/) { EvenRodehInteger.new(LONG_MAX + 1) }
    assert_invalid { EvenRodehInteger.size_in_bits_for_value(-1) }
  end

  def test_levenstein_integer_known_vectors_roundtrip_and_validation
    vectors = {
      0 => "0", 1 => "10", 2 => "1100", 3 => "1101", 4 => "1110000",
      5 => "1110001", 6 => "1110010", 7 => "1110011"
    }
    vectors.each do |value, bits|
      encoded = LevensteinInteger.new(value)
      assert_equal value, encoded.value
      assert_equal bits.length, LevensteinInteger.size_in_bits_for_value(value)
      assert_equal bits, encode_bits(encoded)
      decoded = LevensteinInteger.read_from(MockBitInputStream.new(bits))
      assert_equal value, decoded.value
      assert(decoded == value)
      assert_equal LevensteinInteger.new(value), decoded
    end

    (0...1000).each do |value|
      bits = encode_bits(LevensteinInteger.new(value))
      assert_equal value, LevensteinInteger.read_from(MockBitInputStream.new(bits)).value
    end

    max_bits = encode_bits(LevensteinInteger.new(LONG_MAX))
    assert_equal LONG_MAX, LevensteinInteger.read_from(MockBitInputStream.new(max_bits)).value

    assert_invalid(/Levenstein value out of range/) do
      LevensteinInteger.read_from(MockBitInputStream.new("1" * 65 + "0"))
    end
    assert_invalid(/Levenstein value out of range/) do
      LevensteinInteger.read_from(MockBitInputStream.new("1" * 6 + "0" + "0" * 23))
    end
    assert_invalid(/Unsigned numbers cannot be negative/) { LevensteinInteger.new(-1) }
    assert_invalid(/Value cannot be greater than Maximum/) { LevensteinInteger.new(LONG_MAX + 1) }
    assert_invalid { LevensteinInteger.size_in_bits_for_value(-1) }
  end

  def test_start_stop_integer_known_vectors_roundtrip_and_validation
    vectors = [
      [0, [2, 3], "100"], [3, [2, 3], "111"], [4, [2, 3], "000000"],
      [35, [2, 3], "011111"], [5, [2, 2, 2], "010001"],
      [20, [2, 2, 2], "00000000"], [2, [2], "10"]
    ]
    vectors.each do |value, steps, bits|
      encoded = StartStopInteger.new(value, steps)
      assert_equal value, encoded.value
      assert_equal steps, encoded.step_bits
      assert_equal bits.length, StartStopInteger.size_in_bits_for_value(value, steps)
      assert_equal bits, encode_bits(encoded)
      decoded = StartStopInteger.read_from(MockBitInputStream.new(bits), steps)
      assert_equal value, decoded.value
      assert_equal steps, decoded.step_bits
      assert(decoded == value)
      assert_equal StartStopInteger.new(value, steps), decoded
    end

    assert_equal "010001", encode_bits(StartStopInteger.new(5, 2, 2, 2))
    assert_equal encode_bits(StartStopInteger.new(5, [2, 2, 2])),
                 encode_bits(StartStopInteger.new(value: 5, step_bits: [2, 2, 2]))
    assert_equal 0, StartStopInteger.new([2, 3]).value
    assert_equal "100", encode_bits(StartStopInteger.new([2, 3]))
    assert_equal 0, StartStopInteger.read_from(MockBitInputStream.new("100"), 2, 3).value

    (0..83).each do |value|
      bits = encode_bits(StartStopInteger.new(value, 2, 2, 2))
      decoded = StartStopInteger.read_from(MockBitInputStream.new(bits), [2, 2, 2])
      assert_equal value, decoded.value
    end
    (0..103).each do |value|
      bits = encode_bits(StartStopInteger.new(value, 3, 7))
      assert_equal value, StartStopInteger.read_from(MockBitInputStream.new(bits), [3, 7]).value
    end
    (0..7).each do |value|
      bits = encode_bits(StartStopInteger.new(value, 2, 0))
      assert_equal value, StartStopInteger.read_from(MockBitInputStream.new(bits), [2, 0]).value
    end

    wide_bits = encode_bits(StartStopInteger.new(LONG_MAX, 63))
    assert_equal 63, wide_bits.length
    assert_equal LONG_MAX, StartStopInteger.read_from(MockBitInputStream.new(wide_bits), [63]).value
    split_bits = encode_bits(StartStopInteger.new(LONG_MAX, 62, 1))
    assert_equal 64, split_bits.length
    assert_equal LONG_MAX, StartStopInteger.read_from(MockBitInputStream.new(split_bits), [62, 1]).value

    assert_invalid(/Value does not fit in Start-Stop stages/) { StartStopInteger.new(36, 2, 3) }
    assert_invalid(/Unsigned numbers cannot be negative/) { StartStopInteger.new(-1, 2, 3) }
    assert_invalid(/At least one step width is required/) { StartStopInteger.new(0) }
    assert_invalid(/Step width cannot be negative/) { StartStopInteger.new(0, -1) }
    assert_invalid(/Cumulative width cannot exceed 63/) { StartStopInteger.new(0, 64) }
    assert_invalid(/Cumulative width cannot exceed 63/) { StartStopInteger.new(0, 60, 4) }
    assert_invalid(/A non-final Start-Stop stage cannot have width 63/) do
      StartStopInteger.new(0, 63, 0)
    end
    assert_invalid(/At least one step width is required/) do
      StartStopInteger.read_from(MockBitInputStream.new("0"))
    end
    assert_invalid(/At least one step width is required/) do
      StartStopInteger.size_in_bits_for_value(0)
    end
    assert_invalid(/Value cannot be greater than Maximum/) do
      StartStopInteger.new(LONG_MAX + 1, 63)
    end
  end

  def test_taboo_integer_known_vectors_roundtrip_and_validation
    assert_equal 5, TabooInteger.new(5).value
    assert_equal UnsignedInteger.new(2, 2), TabooInteger.new(5).taboo_pattern
    assert_equal UnsignedInteger.new(10, 4), TabooInteger.new(7, 10).taboo_pattern
    assert_equal UnsignedInteger.new(10, 4), TabooInteger.new(5, base: 10).taboo_pattern
    assert_equal UnsignedInteger.new(10, 4), TabooInteger.new(5, taboo_pattern: 10).taboo_pattern
    assert_equal UnsignedInteger.new(10, 4),
                 TabooInteger.new(5, taboo_pattern: UnsignedInteger.new(10, 4)).taboo_pattern

    default_pattern = UnsignedInteger.new(2, 2)
    base3_pattern = UnsignedInteger.new(3, 2)
    zero_pattern = UnsignedInteger.new(0, 2)
    unary_one = UnsignedInteger.new(1, 1)
    unary_zero = UnsignedInteger.new(0, 1)

    expected = [
      [0, default_pattern, "10"],
      [1, default_pattern, "0010"],
      [2, default_pattern, "0110"],
      [3, default_pattern, "1110"],
      [4, default_pattern, "000010"],
      [0, base3_pattern, "11"],
      [1, base3_pattern, "0011"],
      [2, base3_pattern, "0111"],
      [3, base3_pattern, "1011"],
      [4, base3_pattern, "000011"],
      [0, zero_pattern, "00"],
      [1, zero_pattern, "0100"],
      [2, zero_pattern, "1000"],
      [3, zero_pattern, "1100"],
      [3, unary_one, "0001"],
      [3, unary_zero, "1110"]
    ]
    expected.each do |value, pattern, bits|
      encoded = TabooInteger.new(value, pattern)
      assert_equal value, encoded.value
      assert_equal pattern, encoded.taboo_pattern
      assert_equal bits, encode_bits(encoded)
      decoded = TabooInteger.read_from(MockBitInputStream.new(bits), pattern)
      assert_equal value, decoded.value
      assert_equal pattern, decoded.taboo_pattern
      assert(decoded == value)
      assert_equal TabooInteger.new(value, pattern), decoded
      assert_equal value.to_s, decoded.to_s
      assert_includes decoded.inspect, "TabooInteger"
    end

    assert_equal 2, TabooInteger.new(0).size_in_bits
    assert_equal 4, TabooInteger.new(1).size_in_bits
    assert_equal 4, TabooInteger.new(3).size_in_bits
    assert_equal 6, TabooInteger.new(4).size_in_bits
    assert_equal 9, TabooInteger.new(12, 5).size_in_bits
    assert_equal 9, TabooInteger.size_in_bits_for_value(12, 5)
    assert_equal 9, TabooInteger.size_in_bits_for_value(12, base: 5)

    (0...120).each do |value|
      [2, 3, 4, 5, 10].each do |pattern_value|
        bits = encode_bits(TabooInteger.new(value, pattern_value))
        decoded = TabooInteger.read_from(MockBitInputStream.new(bits), pattern_value)
        assert_equal value, decoded.value
        assert_equal pattern_value, decoded.taboo_pattern.value
      end
    end
    (0...25).each do |value|
      [unary_one, unary_zero].each do |pattern|
        bits = encode_bits(TabooInteger.new(value, pattern))
        assert_equal value, TabooInteger.read_from(MockBitInputStream.new(bits), pattern).value
      end
    end

    [default_pattern, UnsignedInteger.new(10, 4)].each do |pattern|
      bits = encode_bits(TabooInteger.new(LONG_MAX, pattern))
      assert_equal LONG_MAX, TabooInteger.read_from(MockBitInputStream.new(bits), pattern).value
    end

    assert_invalid(/Unsigned numbers cannot be negative/) { TabooInteger.new(-1, 10) }
    assert_invalid(/Value cannot be greater than Maximum/) { TabooInteger.new(LONG_MAX + 1, 10) }
    assert_invalid(/Taboo pattern must have at least one bit/) do
      TabooInteger.new(1, UnsignedInteger.new(0, 0))
    end
    assert_invalid(/Taboo pattern must have at least one bit/) { TabooInteger.new(1, 0) }
    assert_invalid(/Unsigned numbers cannot be negative/) { TabooInteger.new(1, -1) }
    assert_invalid(/Specify either taboo_pattern or base/) { TabooInteger.new(1, 10, base: 10) }
    assert_invalid(/Taboo pattern must have at least one bit/) do
      TabooInteger.read_from(MockBitInputStream.new("0"), 0)
    end
    assert_invalid(/Value too large to decode/) do
      TabooInteger.read_from(MockBitInputStream.new("11" * 45 + "10"), default_pattern)
    end
  end
end
