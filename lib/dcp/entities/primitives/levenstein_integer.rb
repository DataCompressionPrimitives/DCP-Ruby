# frozen_string_literal: true

module DCP
  class LevensteinInteger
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

    def self.encode_levels(value)
      levels = []
      current_value = value
      while current_value > 1
        width = current_value.bit_length - 1
        levels << [current_value, width]
        current_value = width
      end
      levels
    end

    def self.size_in_bits_for_value(value)
      validate_value(value)
      return 1 if value.zero?

      levels = encode_levels(value)
      total_bits = levels.length + 2
      levels.each { |_level_value, width| total_bits += width }
      total_bits
    end

    def self.read_from(bit_input_stream)
      group_count = 0
      while bit_input_stream.read_bit.true?
        group_count += 1
        raise InvalidArgumentError, "Levenstein value out of range." if group_count > 64
      end
      return new(0) if group_count.zero?

      state = 1
      (1...group_count).each do
        raise InvalidArgumentError, "Levenstein value out of range." if state > 62

        next_bits = BitUtil.read_unsigned_long(bit_input_stream, state)
        state = (1 << state) | next_bits
      end
      new(state)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value)
    end

    def write_to(bit_output_stream)
      if @value.zero?
        bit_output_stream.write_bit(Bit::FALSE)
        return nil
      end

      levels = self.class.encode_levels(@value)
      group_count = levels.length + 1
      group_count.times { bit_output_stream.write_bit(Bit::TRUE) }
      bit_output_stream.write_bit(Bit::FALSE)
      levels.reverse_each do |level_value, level_width|
        BitUtil.write_unsigned_long(bit_output_stream, level_value, level_width)
      end
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::LevensteinInteger(#{@value})"
    end

    def ==(other)
      case other
      when LevensteinInteger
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
