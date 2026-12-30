# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../../util"
require_relative "../../io"
require_relative "../bit"

module DCP
  module TimeSeriesCodec
    INTEGER_MAX_VALUE = (1 << 31) - 1

    module_function

    def delta_of_delta(values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      return [] if values.empty?

      result = Array.new(values.length, 0)
      result[0] = values[0]
      return result if values.length == 1

      result[1] = BitUtil.to_signed_64(values[1] - values[0])
      previous_delta = result[1]
      (2...values.length).each do |index|
        delta = BitUtil.to_signed_64(values[index] - values[index - 1])
        result[index] = BitUtil.to_signed_64(delta - previous_delta)
        previous_delta = delta
      end
      result
    end

    def inverse_delta_of_delta(delta_of_delta_values)
      raise InvalidArgumentError, "Delta-of-delta values must not be null." if delta_of_delta_values.nil?
      return [] if delta_of_delta_values.empty?

      values = Array.new(delta_of_delta_values.length, 0)
      values[0] = delta_of_delta_values[0]
      return values if delta_of_delta_values.length == 1

      delta = delta_of_delta_values[1]
      values[1] = BitUtil.to_signed_64(values[0] + delta)
      (2...delta_of_delta_values.length).each do |index|
        delta = BitUtil.to_signed_64(delta + delta_of_delta_values[index])
        values[index] = BitUtil.to_signed_64(values[index - 1] + delta)
      end
      values
    end

    def write_delta_of_delta(output, values)
      encoded = delta_of_delta(values)
      BitUtil.write_unsigned_long(output, encoded.length, 32)
      encoded.each do |value|
        BitUtil.write_unsigned_long(output, ZigZagUtil.zigzag_encode(value), 64)
      end
      nil
    end

    def read_delta_of_delta(input)
      count = BitUtil.read_unsigned_long(input, 32)
      if count < 0 || count > INTEGER_MAX_VALUE
        raise InvalidArgumentError, "Time-series count out of range: #{count}"
      end

      encoded = Array.new(count) do
        ZigZagUtil.zigzag_decode(BitUtil.read_unsigned_long(input, 64))
      end
      inverse_delta_of_delta(encoded)
    end

    def write_xor_doubles(output, values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?

      BitUtil.write_unsigned_long(output, values.length, 32)
      return nil if values.empty?

      previous = double_to_bits(values[0])
      BitUtil.write_unsigned_long(output, previous, 64)
      (1...values.length).each do |index|
        bits = double_to_bits(values[index])
        xor = bits ^ previous
        if xor.zero?
          output.write_bit(Bit::FALSE)
        else
          output.write_bit(Bit::TRUE)
          leading = 64 - xor.bit_length
          trailing = (xor & -xor).bit_length - 1
          meaningful = 64 - leading - trailing
          BitUtil.write_unsigned_long(output, leading, 6)
          BitUtil.write_unsigned_long(output, meaningful - 1, 6)
          BitUtil.write_unsigned_long(output, xor >> trailing, meaningful)
        end
        previous = bits
      end
      nil
    end

    def read_xor_doubles(input)
      count = BitUtil.read_unsigned_long(input, 32)
      if count < 0 || count > INTEGER_MAX_VALUE
        raise InvalidArgumentError, "Time-series count out of range: #{count}"
      end
      return [] if count.zero?

      previous = BitUtil.to_unsigned_64(BitUtil.read_unsigned_long(input, 64))
      values = [bits_to_double(previous)]
      (1...count).each do
        if input.read_bit.true?
          leading = BitUtil.read_unsigned_long(input, 6)
          meaningful = BitUtil.read_unsigned_long(input, 6) + 1
          trailing = 64 - leading - meaningful
          if trailing.negative? || meaningful < 1 || meaningful > 64
            raise InvalidArgumentError, "Invalid XOR double window."
          end
          payload = BitUtil.to_unsigned_64(BitUtil.read_unsigned_long(input, meaningful))
          xor = (payload << trailing) & Constants::MASK_64
          bits = previous ^ xor
        else
          bits = previous
        end
        values << bits_to_double(bits)
        previous = bits
      end
      values
    end

    def double_to_bits(value)
      [value.to_f].pack("G").unpack1("Q>")
    end
    private_class_method :double_to_bits

    def bits_to_double(bits)
      [bits & Constants::MASK_64].pack("Q>").unpack1("G")
    end
    private_class_method :bits_to_double
  end
end
