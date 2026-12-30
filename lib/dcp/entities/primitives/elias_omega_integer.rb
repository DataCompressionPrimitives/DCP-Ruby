# frozen_string_literal: true

module DCP
  class EliasOmegaInteger
    LONG_MAX = (1 << 63) - 1
    UNSIGNED_2_63 = 1 << 63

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
      return 1 if value.zero?

      total_bits = 1
      encode_groups(value).each { |_group_value, group_width| total_bits += group_width }
      total_bits
    end

    def self.encode_groups(value)
      groups = []
      if value == LONG_MAX
        current_value = UNSIGNED_2_63
        current_bit_length = 64
      else
        current_value = value + 1
        current_bit_length = current_value.bit_length
      end
      while current_value != 1
        groups << [current_value, current_bit_length]
        current_value = current_bit_length - 1
        current_bit_length = current_value.zero? ? 0 : current_value.bit_length
      end
      groups
    end

    def self.read_from(bit_input_stream)
      state = 1
      while bit_input_stream.read_bit.true?
        if state < 1 || state > 63
          raise InvalidArgumentError, "Elias Omega value out of range."
        end

        bits_to_read = state
        next_bits = BitUtil.read_unsigned_long(bit_input_stream, bits_to_read)
        if bits_to_read == 63
          unless next_bits.zero?
            raise InvalidArgumentError, "Elias Omega value out of range."
          end
          state = UNSIGNED_2_63
        else
          state = (1 << bits_to_read) | next_bits
        end
      end
      new(state - 1)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value)
    end

    def write_to(bit_output_stream)
      if @value.zero?
        bit_output_stream.write_bit(Bit::FALSE)
        return nil
      end

      groups = self.class.encode_groups(@value)
      groups.reverse_each do |group_value, group_width|
        BitUtil.write_unsigned_long(bit_output_stream, group_value, group_width)
      end
      bit_output_stream.write_bit(Bit::FALSE)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::EliasOmegaInteger(#{@value})"
    end

    def ==(other)
      case other
      when EliasOmegaInteger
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
