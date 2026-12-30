# frozen_string_literal: true

module DCP
  class GolombInteger
    LONG_MAX = (1 << 63) - 1

    attr_reader :value, :parameter

    def initialize(value = 0, parameter = 1)
      self.class.validate_value(value)
      self.class.validate_parameter(parameter)
      @value = value
      @parameter = parameter
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.validate_parameter(parameter)
      raise InvalidArgumentError, "Golomb parameter m must be >= 1. m: #{parameter}" if parameter < 1
      if parameter > LONG_MAX
        raise InvalidArgumentError, "Golomb parameter m must fit in 64 bits. m: #{parameter}"
      end
    end

    def self.size_in_bits_for_value(value, parameter = 1)
      validate_value(value)
      validate_parameter(parameter)
      quotient = value / parameter
      if parameter == 1
        raise InvalidArgumentError, "Golomb size out of range." if quotient == LONG_MAX

        return quotient + 1
      end

      remainder = value % parameter
      total_bits = quotient + 1 + GolombUtil.truncated_binary_size_in_bits(remainder, parameter)
      raise InvalidArgumentError, "Golomb size out of range." if total_bits > LONG_MAX

      total_bits
    end

    def self.read_from(bit_input_stream, parameter = 1)
      validate_parameter(parameter)
      quotient = UnaryInteger.read_from(bit_input_stream).value
      return new(quotient, parameter) if parameter == 1

      remainder = GolombUtil.read_truncated_binary(bit_input_stream, parameter)
      new(GolombUtil.checked_combine(quotient, parameter, remainder), parameter)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @parameter)
    end

    def write_to(bit_output_stream)
      quotient = @value / @parameter
      UnaryInteger.new(quotient).write_to(bit_output_stream)
      return nil if @parameter == 1

      remainder = @value % @parameter
      GolombUtil.write_truncated_binary(bit_output_stream, remainder, @parameter)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::GolombInteger(#{@value}, #{@parameter})"
    end

    def ==(other)
      case other
      when GolombInteger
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
