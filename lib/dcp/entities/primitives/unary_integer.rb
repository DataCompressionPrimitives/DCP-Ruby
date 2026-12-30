# frozen_string_literal: true

module DCP
  class UnaryInteger
    MAXIMUM_REASONABLE_VALUE = 1 << 20

    attr_reader :value

    def initialize(value = 0)
      if value.negative?
        raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}"
      end
      if value > MAXIMUM_REASONABLE_VALUE
        raise InvalidArgumentError,
              "Unary value exceeds reasonable limit #{MAXIMUM_REASONABLE_VALUE}. Value: #{value}"
      end

      @value = value
    end

    def self.size_in_bits_for_value(value)
      if value.negative?
        raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}"
      end
      if value > MAXIMUM_REASONABLE_VALUE
        raise InvalidArgumentError,
              "Unary value exceeds reasonable limit #{MAXIMUM_REASONABLE_VALUE}. Value: #{value}"
      end

      value + 1
    end

    def self.read_from(bit_input_stream)
      count = 0
      while bit_input_stream.read_bit.true?
        count += 1
        if count > MAXIMUM_REASONABLE_VALUE
          raise InvalidArgumentError,
                "Unary value exceeds reasonable limit #{MAXIMUM_REASONABLE_VALUE}."
        end
      end
      new(count)
    end

    def size_in_bits
      @value + 1
    end

    def write_to(bit_output_stream)
      @value.times { bit_output_stream.write_bit(Bit::TRUE) }
      bit_output_stream.write_bit(Bit::FALSE)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::UnaryInteger(#{@value})"
    end

    def ==(other)
      case other
      when UnaryInteger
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
