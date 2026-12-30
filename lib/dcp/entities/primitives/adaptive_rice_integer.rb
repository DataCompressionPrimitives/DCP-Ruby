# frozen_string_literal: true

module DCP
  class AdaptiveRiceInteger
    LONG_MAX = (1 << 63) - 1
    QUOTIENT_LOW = 0
    QUOTIENT_HIGH = 7
    MAXIMUM_K = 60

    attr_reader :value, :parameter, :next_parameter

    def initialize(value = 0, parameter = 0)
      self.class.validate_value(value)
      self.class.validate_parameter(parameter)
      @value = value
      @parameter = parameter
      quotient = parameter == 63 ? 0 : value >> parameter
      @next_parameter = self.class.adjust_parameter(parameter, quotient)
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.validate_parameter(parameter)
      return if parameter >= 0 && parameter <= 63

      raise InvalidArgumentError, "Adaptive Rice parameter k must be in range 0-63. k: #{parameter}"
    end

    def self.adjust_parameter(parameter, quotient)
      return parameter - 1 if quotient <= QUOTIENT_LOW && parameter > 0
      return parameter + 1 if quotient >= QUOTIENT_HIGH && parameter < MAXIMUM_K

      parameter
    end

    def self.size_in_bits_for_value(value, parameter = 0)
      validate_value(value)
      validate_parameter(parameter)
      quotient = parameter == 63 ? 0 : value >> parameter
      total_bits = EliasGammaInteger.size_in_bits_for_value(quotient) + parameter
      raise InvalidArgumentError, "Adaptive Rice size out of range." if total_bits > LONG_MAX

      total_bits
    end

    def self.read_from(bit_input_stream, parameter = 0)
      validate_parameter(parameter)
      quotient = EliasGammaInteger.read_from(bit_input_stream).value
      decoded_value =
        if parameter.zero?
          quotient
        else
          remainder = BitUtil.read_unsigned_long(bit_input_stream, parameter)
          if parameter == 63
            if quotient != 0
              raise InvalidArgumentError, "Adaptive Rice decoded value out of range."
            end
            remainder
          else
            if quotient > (LONG_MAX >> parameter)
              raise InvalidArgumentError, "Adaptive Rice decoded value out of range."
            end
            (quotient << parameter) | remainder
          end
        end
      new(decoded_value, parameter)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @parameter)
    end

    def write_to(bit_output_stream)
      GolombUtil.write_gamma_with_raw_remainder(bit_output_stream, @value, @parameter)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::AdaptiveRiceInteger(#{@value}, #{@parameter})"
    end

    def ==(other)
      case other
      when AdaptiveRiceInteger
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
