# frozen_string_literal: true

module DCP
  class EliasGammaInteger
    LONG_MAX = (1 << 63) - 1

    attr_reader :value

    def initialize(value = 0)
      self.class.validate_value(value)
      @value = value
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.size_in_bits_for_value(value)
      validate_value(value)
      return 127 if value == LONG_MAX

      shifted_value = value + 1
      leading_zero_bits = shifted_value.bit_length - 1
      leading_zero_bits * 2 + 1
    end

    def self.read_from(bit_input_stream)
      leading_zero_bits = 0
      while !bit_input_stream.read_bit.true?
        leading_zero_bits += 1
        if leading_zero_bits > 63
          raise InvalidArgumentError, "Elias Gamma value out of range."
        end
      end
      if leading_zero_bits == 63
        remaining_bits = BitUtil.read_unsigned_long(bit_input_stream, 63)
        unless remaining_bits.zero?
          raise InvalidArgumentError, "Elias Gamma value out of range."
        end
        return new(LONG_MAX)
      end

      remaining_bits = BitUtil.read_unsigned_long(bit_input_stream, leading_zero_bits)
      new(((1 << leading_zero_bits) | remaining_bits) - 1)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value)
    end

    def write_to(bit_output_stream)
      if @value == LONG_MAX
        63.times { bit_output_stream.write_bit(Bit::FALSE) }
        bit_output_stream.write_bit(Bit::TRUE)
        63.times { bit_output_stream.write_bit(Bit::FALSE) }
        return nil
      end

      shifted_value = @value + 1
      bit_length = shifted_value.bit_length
      leading_zero_bits = bit_length - 1
      leading_zero_bits.times { bit_output_stream.write_bit(Bit::FALSE) }
      BitUtil.write_unsigned_long(bit_output_stream, shifted_value, bit_length)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::EliasGammaInteger(#{@value})"
    end

    def ==(other)
      case other
      when EliasGammaInteger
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
