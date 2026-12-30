# frozen_string_literal: true

module DCP
  class Bit
    attr_reader :value

    def initialize(value)
      @value = value ? true : false
      freeze
    end
    private_class_method :new

    TRUE = new(true)
    FALSE = new(false)

    class << self
      def from_bool(value)
        return value if value.is_a?(Bit)

        case value
        when true, 1 then TRUE
        when false, nil, 0 then FALSE
        else
          raise InvalidArgumentError, "Expected a boolean or 0/1. Value: #{value.inspect}"
        end
      end

      def from_str(value)
        return FALSE if value == "0"
        return TRUE if value == "1"

        raise InvalidArgumentError, "Value should be 0 or 1. Value: #{value}"
      end
      alias from_char from_str

      def from_int(value)
        return FALSE if value.zero?
        return TRUE if value == 1

        raise InvalidArgumentError, "Value should be 0 or 1. Value: #{value}"
      end
    end

    def true?
      @value
    end

    def false?
      !@value
    end

    def to_i
      @value ? 1 : 0
    end

    def to_b
      @value
    end

    def to_s
      @value ? "1" : "0"
    end

    def inspect
      "DCP::Bit.#{@value ? 'TRUE' : 'FALSE'}"
    end

    def ==(other)
      other.is_a?(Bit) && @value == other.value
    end
    alias eql? ==

    def hash
      @value.hash
    end
  end
end
