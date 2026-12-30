# frozen_string_literal: true

module DCP
  module GolombUtil
    LONG_MAX = (1 << 63) - 1

    module_function

    def ceil_log2(divisor)
      raise InvalidArgumentError, "Divisor must be >= 1. Divisor: #{divisor}" if divisor < 1
      return 0 if divisor == 1

      (divisor - 1).bit_length
    end

    def threshold(bit_count, divisor)
      return 0 if bit_count <= 0
      return (1 << 63) - divisor if bit_count == 63

      (1 << bit_count) - divisor
    end

    def write_truncated_binary(bit_output_stream, remainder, divisor)
      bit_count = ceil_log2(divisor)
      return nil if bit_count.zero?

      cutoff = threshold(bit_count, divisor)
      if remainder < cutoff
        BitUtil.write_unsigned_long(bit_output_stream, remainder, bit_count - 1)
      else
        BitUtil.write_unsigned_long(bit_output_stream, remainder + cutoff, bit_count)
      end
      nil
    end

    def read_truncated_binary(bit_input_stream, divisor)
      bit_count = ceil_log2(divisor)
      return 0 if bit_count.zero?

      cutoff = threshold(bit_count, divisor)
      return BitUtil.read_unsigned_long(bit_input_stream, bit_count) if cutoff.zero?

      first_bits = BitUtil.read_unsigned_long(bit_input_stream, bit_count - 1)
      return first_bits if first_bits < cutoff

      extra_bit = bit_input_stream.read_bit.to_i
      ((first_bits << 1) | extra_bit) - cutoff
    end

    def truncated_binary_size_in_bits(remainder, divisor)
      bit_count = ceil_log2(divisor)
      return 0 if bit_count.zero?

      cutoff = threshold(bit_count, divisor)
      remainder < cutoff ? bit_count - 1 : bit_count
    end

    def write_gamma_with_raw_remainder(bit_output_stream, value, parameter)
      quotient = parameter == 63 ? 0 : value >> parameter
      EliasGammaInteger.new(quotient).write_to(bit_output_stream)
      BitUtil.write_unsigned_long(bit_output_stream, value, parameter) if parameter > 0
      nil
    end

    def checked_combine(quotient, divisor, remainder)
      if quotient.negative? || divisor <= 0 || remainder.negative?
        raise InvalidArgumentError, "Decoded value out of range."
      end
      if quotient > LONG_MAX / divisor
        raise InvalidArgumentError, "Decoded value out of range."
      end

      product = quotient * divisor
      if remainder > LONG_MAX - product
        raise InvalidArgumentError, "Decoded value out of range."
      end

      product + remainder
    end
  end
end
