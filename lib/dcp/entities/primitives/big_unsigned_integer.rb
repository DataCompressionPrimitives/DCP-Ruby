# frozen_string_literal: true

module DCP
  class BigUnsignedInteger
    attr_reader :value, :size_in_bits

    def initialize(value = 0, size_in_bits = nil)
      if size_in_bits.nil?
        raise InvalidArgumentError, "Value must not be null." if value.nil?

        size_in_bits = value
        value = 0
      end
      raise InvalidArgumentError, "Value must not be null." if value.nil?
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value < 0
      raise InvalidArgumentError, "Size cannot be negative. Size: #{size_in_bits}" if size_in_bits < 0
      if value.bit_length > size_in_bits
        raise InvalidArgumentError,
              "Value does not fit in given size. Value: #{value} Size: #{size_in_bits}"
      end

      @value = value
      @size_in_bits = size_in_bits
    end

    def self.read_from(bit_input_stream, size_in_bits)
      new(size_in_bits)
      decoded_value = 0
      size_in_bits.times do
        decoded_value <<= 1
        decoded_value |= 1 if bit_input_stream.read_bit.true?
      end
      new(decoded_value, size_in_bits)
    end

    def write_to(bit_output_stream)
      (size_in_bits - 1).downto(0) do |bit_iter|
        bit_output_stream.write_bit(((value >> bit_iter) & 1).zero? ? Bit::FALSE : Bit::TRUE)
      end
      nil
    end

    def to_i
      @value
    end

    def to_s
      @value.to_s
    end

    def inspect
      "#<DCP::BigUnsignedInteger value=#{@value} size_in_bits=#{@size_in_bits}>"
    end

    def ==(other)
      case other
      when BigUnsignedInteger
        @value == other.value
      when Numeric
        @value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      @value.hash
    end
  end
end
