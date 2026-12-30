# frozen_string_literal: true

module DCP
  class EvenRodehInteger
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

    def self.encode_chain(value)
      chain = []
      current_value = value
      while current_value > 3
        chain << current_value
        current_value = current_value.bit_length
      end
      chain
    end

    def self.size_in_bits_for_value(value)
      validate_value(value)
      return 3 if value <= 3

      chain = encode_chain(value)
      total_bits = 4
      (0...(chain.length - 1)).each { |index| total_bits += chain[index].bit_length }
      total_bits
    end

    def self.read_from(bit_input_stream)
      value = BitUtil.read_unsigned_long(bit_input_stream, 3)
      if value > 3
        loop do
          continuation_bit = bit_input_stream.read_bit
          break unless continuation_bit.true?
          raise InvalidArgumentError, "Even-Rodeh value out of range." if value > 63

          bits_to_read = value - 1
          raise InvalidArgumentError, "Even-Rodeh value out of range." if bits_to_read > 62

          next_bits = BitUtil.read_unsigned_long(bit_input_stream, bits_to_read)
          value = (1 << bits_to_read) | next_bits
        end
      end
      new(value)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value)
    end

    def write_to(bit_output_stream)
      if @value <= 3
        BitUtil.write_unsigned_long(bit_output_stream, @value, 3)
        return nil
      end

      chain = self.class.encode_chain(@value)
      inner_value = chain.pop
      BitUtil.write_unsigned_long(bit_output_stream, inner_value, 3)
      chain.reverse_each do |current_value|
        bits_to_write = current_value.bit_length - 1
        bit_output_stream.write_bit(Bit::TRUE)
        BitUtil.write_unsigned_long(bit_output_stream, current_value, bits_to_write)
      end
      bit_output_stream.write_bit(Bit::FALSE)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::EvenRodehInteger(#{@value})"
    end

    def ==(other)
      case other
      when EvenRodehInteger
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
