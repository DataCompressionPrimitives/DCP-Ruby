# frozen_string_literal: true

module DCP
  class BigInteger
    attr_reader :value, :size_in_bits

    def initialize(value = 0, size_in_bits = nil)
      if size_in_bits.nil?
        raise InvalidArgumentError, "Value must not be null." if value.nil?

        size_in_bits = value
        value = 0
      end
      raise InvalidArgumentError, "Value must not be null." if value.nil?
      raise InvalidArgumentError, "Size must be at least 1. Size: #{size_in_bits}" if size_in_bits < 1

      magnitude = value.abs
      if magnitude.bit_length > size_in_bits - 1
        raise InvalidArgumentError,
              "Value does not fit in given size. Value: #{value} Size: #{size_in_bits}"
      end

      @value = value
      @size_in_bits = size_in_bits
    end

    def self.read_from(bit_input_stream, size_in_bits)
      new(size_in_bits)
      is_negative = Boolean.read_from(bit_input_stream).value
      magnitude = BigUnsignedInteger.read_from(bit_input_stream, size_in_bits - 1).value
      new(is_negative ? -magnitude : magnitude, size_in_bits)
    end

    def write_to(bit_output_stream)
      is_negative = @value < 0
      Boolean.new(is_negative).write_to(bit_output_stream)
      BigUnsignedInteger.new(@value.abs, @size_in_bits - 1).write_to(bit_output_stream)
      nil
    end

    def to_i
      @value
    end

    def to_s
      @value.to_s
    end

    def inspect
      "#<DCP::BigInteger value=#{@value} size_in_bits=#{@size_in_bits}>"
    end

    def ==(other)
      case other
      when BigInteger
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
