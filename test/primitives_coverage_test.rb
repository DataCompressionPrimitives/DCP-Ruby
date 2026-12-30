# frozen_string_literal: true

require_relative "test_helper"

class PrimitivesCoverageTest < Minitest::Test
  include DCP

  LONG_MAX = (1 << 63) - 1

  class RawBits
    def initialize(values)
      @values = values
    end

    def first(count)
      @values.first(count)
    end

    def length
      @values.length
    end
  end

  def assert_invalid
    assert_raises(InvalidArgumentError) { yield }
  end

  def test_pc_adaptive_rice_integer_edge_cases
    assert_invalid { AdaptiveRiceInteger.new(1 << 63) }
    value = AdaptiveRiceInteger.new(5, 2)
    assert_equal "5", value.to_s
    assert_equal "DCP::AdaptiveRiceInteger(5, 2)", value.inspect
    assert_equal value, AdaptiveRiceInteger.new(5, 2)
    assert_equal value, 5
    refute_equal value, "5"
    assert_equal 5.hash, value.hash
  end

  def test_pc_exponential_golomb_integer_edge_cases
    assert_invalid { ExponentialGolombInteger.new(1 << 63) }
    value = ExponentialGolombInteger.new(7, 3)
    assert_equal "7", value.to_s
    assert_equal "DCP::ExponentialGolombInteger(7, 3)", value.inspect
    assert_equal value, ExponentialGolombInteger.new(7, 3)
    assert_equal value, 7
    refute_equal value, :seven
    assert_equal 7.hash, value.hash
  end

  def test_pc_escape_integer_kwargs_and_range_errors
    value = EscapeInteger.new(value: 3, block_bits: 2)
    assert_equal 3, value.value
    assert_equal [2], value.block_bits
    assert_equal 4, EscapeInteger.size_in_bits_for_value(0, value: 5, block_bits: 4)
    from_extra = EscapeInteger.new(1, nil, 4)
    assert_equal [4], from_extra.block_bits
    from_array = EscapeInteger.new(1, [2, 3])
    assert_equal [2, 3], from_array.block_bits

    from_kwargs_read = EscapeInteger.read_from(MockBitInputStream.new("10"), block_bits: [2])
    assert_equal 2, from_kwargs_read.value
    assert_invalid do
      EscapeInteger.read_from(MockBitInputStream.new("1" * 126), [63, 63, 1])
    end
    assert_invalid do
      EscapeInteger.read_from(MockBitInputStream.new("11#{'1' * 63}"), [2, 63])
    end

    value = EscapeInteger.new(3, 2)
    assert_equal "3", value.to_s
    assert_equal "DCP::EscapeInteger(3, [2])", value.inspect
    assert_equal value, EscapeInteger.new(3, 2)
    assert_equal value, 3
    refute_equal value, "3"
    assert_equal 3.hash, value.hash
  end

  def test_pc_gamma_golomb_integer_edge_cases
    assert_invalid { GammaGolombInteger.new(0, 1 << 63) }
    value = GammaGolombInteger.new(9, 3)
    assert_equal "9", value.to_s
    assert_equal "DCP::GammaGolombInteger(9, 3)", value.inspect
    assert_equal value, GammaGolombInteger.new(9, 3)
    assert_equal value, 9
    refute_equal value, Object.new
    assert_equal 9.hash, value.hash
  end

  def test_pc_rice_integer_edge_cases
    assert_invalid { RiceInteger.new(1 << 63) }
    assert_invalid { RiceInteger.size_in_bits_for_value(LONG_MAX, 0) }
    value = RiceInteger.new(6, 2)
    assert_equal "6", value.to_s
    assert_equal "DCP::RiceInteger(6, 2)", value.inspect
    assert_equal value, RiceInteger.new(6, 2)
    assert_equal value, 6
    refute_equal value, []
    assert_equal 6.hash, value.hash
  end

  def test_pc_fibonacci_integer_edge_cases
    assert_equal(-1, FibonacciInteger.highest_index(0))
    count = FibonacciInteger::FIBONACCI_NUMBERS.length
    assert_invalid do
      FibonacciInteger.read_from(MockBitInputStream.new(("0" * count) + "1"))
    end
    value = FibonacciInteger.new(12)
    assert_equal "12", value.to_s
    assert_equal "DCP::FibonacciInteger(12)", value.inspect
    assert_equal value, FibonacciInteger.new(12)
    assert_equal value, 12
    refute_equal value, "12"
    assert_equal 12.hash, value.hash
  end

  def test_pc_elias_delta_integer_edge_cases
    value = EliasDeltaInteger.new(14)
    assert_equal "14", value.to_s
    assert_equal "DCP::EliasDeltaInteger(14)", value.inspect
    assert_equal value, EliasDeltaInteger.new(14)
    assert_equal value, 14
    refute_equal value, :x
    assert_equal 14.hash, value.hash
  end

  def test_pc_elias_omega_integer_edge_cases
    bits = "1" + "0" + "1" + "01" + "1" + "11111" + "1" + ("0" * 62) + "1"
    assert_invalid { EliasOmegaInteger.read_from(MockBitInputStream.new(bits)) }
    value = EliasOmegaInteger.new(20)
    assert_equal "20", value.to_s
    assert_equal "DCP::EliasOmegaInteger(20)", value.inspect
    assert_equal value, EliasOmegaInteger.new(20)
    assert_equal value, 20
    refute_equal value, Object.new
    assert_equal 20.hash, value.hash
  end

  def test_pc_elias_gamma_integer_edge_cases
    value = EliasGammaInteger.new(11)
    assert_equal "11", value.to_s
    assert_equal "DCP::EliasGammaInteger(11)", value.inspect
    assert_equal value, EliasGammaInteger.new(11)
    assert_equal value, 11
    refute_equal value, 1.5
    refute_equal value, Object.new
    assert_equal 11.hash, value.hash
  end

  def test_pc_start_stop_integer_branches_and_errors
    assert_invalid { StartStopInteger.build_stages([]) }
    assert_invalid { StartStopInteger.build_stages([1, 61, 0, 0]) }
    assert_invalid { StartStopInteger.build_stages([1, 61, 0]) }
    assert_invalid { StartStopInteger.size_in_bits_for_value(10, [1]) }
    assert_invalid { StartStopInteger.read_from(MockBitInputStream.new("0#{'1' * 63}"), [62, 1]) }

    assert_equal 3, StartStopInteger.size_in_bits_for_value(0, value: 3, step_bits: [2, 2])
    decoded = StartStopInteger.read_from(MockBitInputStream.new("10"), step_bits: [2])
    assert_equal 2, decoded.value

    from_kwargs = StartStopInteger.new(value: 2, step_bits: [2])
    assert_equal 2, from_kwargs.value
    value = StartStopInteger.new(2, [2])
    assert_equal "2", value.to_s
    assert_equal "DCP::StartStopInteger(2, [2])", value.inspect
    assert_equal value, StartStopInteger.new(2, [2])
    assert_equal value, 2
    refute_equal value, "2"
    assert_equal 2.hash, value.hash
    assert_invalid { value.send(:find_stage, 10) }
  end

  def test_pc_boolean_branches
    assert_equal true, Boolean.new(1).value
    assert_equal false, Boolean.new(0).value
    assert_equal true, Boolean.new(true).true?
    assert_equal true, Boolean.new(false).false?
    assert_equal false, Boolean.new(true).false?
    assert_invalid { Boolean.new(:bad) }
  end

  def test_pc_decimal_branches
    assert_equal true, DecimalIntegral.new(true, 1, 2, DecimalFormat::IEEE_754_FLOAT_32).negative?
    assert_equal false, DecimalIntegral.new(false, 0, 0, DecimalFormat::IEEE_754_FLOAT_32).negative?
    assert_match(/DCP::DecimalIntegral/, DecimalIntegral.new.inspect)

    half = DecimalFormat::IEEE_754_HALF_16
    di1 = DecimalIntegral.new(false, 0, 0, half)
    di2 = DecimalIntegral.new(true, 1, 1, half)
    id1 = IntegralDecimal.new(di1)
    id2 = IntegralDecimal.new(di2)
    assert_nil id1.value
    assert_match(/DCP::IntegralDecimal/, id1.inspect)
    assert_equal false, id1 == id2
    assert_equal true, id1 == IntegralDecimal.new(DecimalIntegral.new(false, 0, 0, half))
    assert_equal true, id1 == di1
    assert_equal false, id1 == Object.new

    assert_equal true, Decimal.float_equal?(Float::NAN, Float::NAN)
    assert_equal false, Decimal.float_equal?(Float::NAN, 1.0)

    from_double = Decimal.from_double(1.5)
    assert_in_delta 1.5, from_double.value, 1e-9
    from_float = Decimal.from_float(-1.5)
    assert_in_delta(-1.5, from_float.value, 1e-6)

    assert_equal true, from_double == IntegralDecimal.new(from_double.decimal_integral)
    assert_equal true, IntegralDecimal.new(from_double.decimal_integral) == 1.5
    assert_equal from_double.decimal_integral.hash, from_double.hash
  end

  def test_pc_big_decimal_branches
    assert_invalid { DecimalNumber.parse("1e999999999999") }
    assert_equal Rational(123, 100), DecimalNumber.new(123, 2).to_rational
    assert_equal Rational(12_300, 1), DecimalNumber.new(123, -2).to_rational
    assert_invalid { BigDecimal.new("12.5") }
    assert_equal "5", BigDecimal.new(5, 10, 10).to_s
    assert_invalid { BigDecimal.new(:symbol, 10, 10) }
    assert_invalid { BigDecimal.new(true, 10, 10) }
    assert_equal true, BigDecimal.new(5, 10, 10) == 5
    assert_equal false, BigDecimal.new(5, 10, 10) == "5"
    assert_equal true, BigDecimal.new(5, 10, 10) == DecimalNumber.new(5, 0)
  end

  def test_pc_levenstein_even_rodeh_comma_golomb_and_taboo_edge_cases
    levenstein = LevensteinInteger.new(9)
    assert_equal "9", levenstein.to_s
    assert_equal "DCP::LevensteinInteger(9)", levenstein.inspect
    assert_equal levenstein, LevensteinInteger.new(9)
    assert_equal levenstein, 9
    refute_equal levenstein, :nine
    assert_equal 9.hash, levenstein.hash

    even = EvenRodehInteger.new(9)
    assert_equal "9", even.to_s
    assert_equal "DCP::EvenRodehInteger(9)", even.inspect
    assert_equal even, EvenRodehInteger.new(9)
    assert_equal even, 9
    refute_equal even, []
    assert_equal 9.hash, even.hash

    comma = CommaInteger.new(9, 2)
    assert_equal "9", comma.to_s
    assert_equal "DCP::CommaInteger(9, 2)", comma.inspect
    assert_equal comma, CommaInteger.new(9, 3)
    assert_equal comma, 9
    refute_equal comma, Object.new
    assert_equal 9.hash, comma.hash
    assert_invalid { CommaInteger.new(1 << 63) }

    assert_invalid { GolombInteger.new(0, 1 << 63) }
    assert_invalid { GolombInteger.size_in_bits_for_value(LONG_MAX, 1) }
    golomb = GolombInteger.new(9, 2)
    assert_equal "9", golomb.to_s
    assert_equal "DCP::GolombInteger(9, 2)", golomb.inspect
    assert_equal golomb, GolombInteger.new(9, 2)
    assert_equal golomb, 9
    refute_equal golomb, Object.new
    assert_equal 9.hash, golomb.hash

    assert_equal 0, TabooInteger.number_of_digits_for(0, 3)
    assert_equal 9, TabooInteger.new(value: 9).value
    assert_equal 6, TabooInteger.size_in_bits_for_value(0, value: 5, taboo_pattern: 2)
    decoded = TabooInteger.read_from(MockBitInputStream.new("00#{'10'}"), taboo_pattern: 2)
    assert_equal 1, decoded.value

    v = LONG_MAX / 3
    digits = []
    remainder = v
    while remainder.positive?
      digits << (remainder % 3)
      remainder /= 3
    end
    encoded = digits.reverse.map { |digit| digit.zero? ? "00" : (digit == 1 ? "01" : "11") }.join
    assert_invalid { TabooInteger.read_from(MockBitInputStream.new(encoded + "11"), 2) }
    assert_invalid { TabooInteger.read_from(MockBitInputStream.new("00" * 41), 2) }
    assert_invalid { TabooInteger.read_from(MockBitInputStream.new(encoded + "0110"), 2) }

    taboo = TabooInteger.new(5, 2)
    assert_equal "5", taboo.to_s
    assert_match(/DCP::TabooInteger/, taboo.inspect)
    assert_equal taboo, TabooInteger.new(5, 2)
    assert_equal taboo, 5
    refute_equal taboo, Object.new
    assert_equal 5.hash, taboo.hash
  end

  def test_pc_boldi_vigna_unsigned_unary_golomb_util_and_base128
    assert_invalid do
      BoldiVignaInteger.read_from(MockBitInputStream.new(("0" * 65) + "1"), 2)
    end
    assert_invalid do
      BoldiVignaInteger.read_from(MockBitInputStream.new("000001"), 15)
    end
    boldi = BoldiVignaInteger.new(13, 2)
    assert_equal "13", boldi.to_s
    assert_equal "DCP::BoldiVignaInteger(13, 2)", boldi.inspect
    assert_equal boldi, BoldiVignaInteger.new(13, 3)
    assert_equal boldi, 13
    refute_equal boldi, Object.new
    assert_equal 13.hash, boldi.hash

    unsigned = UnsignedInteger.new(5, 4)
    assert_equal 5, unsigned.to_i
    enum = unsigned.each
    assert_kind_of Enumerator, enum
    assert_equal [Bit::FALSE, Bit::TRUE, Bit::FALSE, Bit::TRUE], enum.to_a

    assert_invalid { UnaryInteger.size_in_bits_for_value(-1) }

    assert_invalid { GolombUtil.ceil_log2(0) }
    assert_equal 0, GolombUtil.ceil_log2(1)
    assert_equal 0, GolombUtil.threshold(0, 5)
    assert_nil GolombUtil.write_truncated_binary(MockBitOutputStream.new, 0, 1)
    assert_equal 0, GolombUtil.read_truncated_binary(MockBitInputStream.new(""), 1)
    assert_equal 0, GolombUtil.truncated_binary_size_in_bits(0, 1)
    assert_invalid { GolombUtil.checked_combine(-1, 1, 0) }
    assert_invalid { GolombUtil.checked_combine(0, 0, 0) }
    assert_invalid { GolombUtil.checked_combine(0, 1, -1) }
    assert_invalid { GolombUtil.checked_combine(LONG_MAX, 1, 1) }

    assert_equal "DCP::Base128Varint.of_unsigned(5)", Base128Varint.of_unsigned(5).inspect
    assert_equal "DCP::Base128Varint.of_signed(-5)", Base128Varint.of_signed(-5).inspect
  end

  def test_pc_bit_and_bit_buffer_branches
    assert_invalid { Bit.from_bool(2) }
    assert_equal true, Bit::TRUE.to_b
    assert_equal false, Bit::FALSE.to_b
    assert_equal "DCP::Bit.TRUE", Bit::TRUE.inspect
    assert_equal "DCP::Bit.FALSE", Bit::FALSE.inspect
    assert_equal Bit::FALSE, Bit.from_int(0)
    assert_equal Bit::TRUE, Bit.from_int(1)
    assert_equal Bit::TRUE.hash, Bit.from_bool(true).hash

    limited = BitBuffer.from_bits([1, 0, 1, 1], 2)
    assert_equal "10", limited.to_s
    assert_invalid { BitBuffer.from_string("") }
    buffer = BitBuffer.new(4)
    buffer[-1] = 1
    assert_equal Bit::TRUE, buffer[3]
    assert_raises(IndexOutOfBoundsError) { buffer[10] = 1 }
    assert_kind_of Enumerator, buffer.each
    assert_equal "0001", buffer.to_s
    assert_equal 'DCP::BitBuffer("0001")', buffer.inspect
    assert_raises(IndexOutOfBoundsError) { buffer.sub_buffer(-1) }
    assert_raises(IndexOutOfBoundsError) { buffer.sub_buffer(0, 10) }
    assert_equal "0010", BitBuffer.new(2).append(RawBits.new([1, 0]), 2).to_s
    assert_equal "0100", BitBuffer.new(1).append([1, 0], 3).to_s
    assert_equal "010", BitBuffer.new(1).append([1, 0]).to_s
  end
end
