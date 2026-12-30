# frozen_string_literal: true

module DCP
  class Boolean
    attr_reader :value

    def initialize(value = false)
      if value.is_a?(Bit)
        @value = value.true?
      elsif value == true || value == false
        @value = value
      elsif value.is_a?(Integer) && (value == 0 || value == 1)
        @value = value == 1
      else
        raise InvalidArgumentError, "Expected bool or Bit. Value: #{value.inspect}"
      end
    end

    def self.from_bit(bit_value)
      new(bit_value)
    end

    def self.read_from(bit_input_stream)
      new(bit_input_stream.read_bit)
    end

    def write_to(bit_output_stream)
      bit_output_stream.write_bit(@value ? Bit::TRUE : Bit::FALSE)
      nil
    end

    def true?
      @value
    end

    def false?
      !@value
    end

    def to_b
      @value
    end
    alias bool to_b

    def to_s
      @value ? "true" : "false"
    end

    def inspect
      "DCP::Boolean(#{@value})"
    end

    def ==(other)
      case other
      when Boolean
        @value == other.value
      when Bit
        @value == other.true?
      when true, false
        @value == other
      when String
        return false unless other == "0" || other == "1"

        (other == "1") == @value
      when Numeric
        return !@value if other == 0
        return @value if other == 1

        false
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
