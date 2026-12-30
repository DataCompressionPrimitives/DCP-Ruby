# frozen_string_literal: true

module DCP
  class EliasDeltaInteger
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
      bit_length = value == LONG_MAX ? 64 : (value + 1).bit_length
      leading_zero_bits = bit_length - 1
      EliasGammaInteger.size_in_bits_for_value(leading_zero_bits) + leading_zero_bits
    end

    def self.read_from(bit_input_stream)
      leading_zero_bits = EliasGammaInteger.read_from(bit_input_stream).value
      if leading_zero_bits > 63
        raise InvalidArgumentError, "Elias Delta value out of range."
      end
      if leading_zero_bits == 63
        remaining_bits = BitUtil.read_unsigned_long(bit_input_stream, 63)
        unless remaining_bits.zero?
          raise InvalidArgumentError, "Elias Delta value out of range."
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
        EliasGammaInteger.new(63).write_to(bit_output_stream)
        BitUtil.write_unsigned_long(bit_output_stream, 0, 63)
        return nil
      end

      shifted_value = @value + 1
      bit_length = shifted_value.bit_length
      leading_zero_bits = bit_length - 1
      EliasGammaInteger.new(leading_zero_bits).write_to(bit_output_stream)
      BitUtil.write_unsigned_long(bit_output_stream, shifted_value, leading_zero_bits)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::EliasDeltaInteger(#{@value})"
    end

    def ==(other)
      case other
      when EliasDeltaInteger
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
