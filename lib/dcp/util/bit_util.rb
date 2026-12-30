# frozen_string_literal: true

module DCP
  module BitUtil
    module_function

    def to_unsigned_64(value)
      value & Constants::MASK_64
    end

    def to_signed_64(value)
      unsigned = to_unsigned_64(value)
      unsigned >= (1 << 63) ? unsigned - (1 << 64) : unsigned
    end

    def write_unsigned_long(output, value, size_in_bits)
      raise InvalidArgumentError, "Size cannot be negative. Size: #{size_in_bits}" if size_in_bits.negative?

      (size_in_bits - Constants::BITS_IN_A_LONG).times { output.write_bit(Bit::FALSE) } if size_in_bits > Constants::BITS_IN_A_LONG
      bits_to_write = [size_in_bits, Constants::BITS_IN_A_LONG].min
      unsigned = to_unsigned_64(value)
      (bits_to_write - 1).downto(0) do |bit|
        output.write_bit(((unsigned >> bit) & 1).zero? ? Bit::FALSE : Bit::TRUE)
      end
    end

    def read_unsigned_long(input, size_in_bits)
      raise InvalidArgumentError, "Size cannot be negative. Size: #{size_in_bits}" if size_in_bits.negative?

      [size_in_bits - Constants::BITS_IN_A_LONG, 0].max.times do
        raise InvalidArgumentError, "Value does not fit in 64 bits. Width: #{size_in_bits}" if input.read_bit.true?
      end
      bits_to_read = [size_in_bits, Constants::BITS_IN_A_LONG].min
      value = 0
      bits_to_read.times { value = (value << 1) | input.read_bit.to_i }
      to_signed_64(value)
    end
  end
end
