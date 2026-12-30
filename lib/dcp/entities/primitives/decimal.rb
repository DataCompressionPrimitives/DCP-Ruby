# frozen_string_literal: true

module DCP
  class DecimalFormat
    attr_reader :name, :sign_bits, :exponent_bits, :mantissa_bits, :exponent_bias

    def initialize(name, sign_bits, exponent_bits, mantissa_bits)
      @name = name
      @sign_bits = sign_bits
      @exponent_bits = exponent_bits
      @mantissa_bits = mantissa_bits
      @exponent_bias = (1 << (exponent_bits - 1)) - 1
    end

    def to_s
      "#{@name} SignBits: #{@sign_bits} ExponentBits: #{@exponent_bits}, " \
        "MantissaBits: #{@mantissa_bits}"
    end
    alias inspect to_s

    def ==(other)
      other.is_a?(DecimalFormat) && @name == other.name
    end
    alias eql? ==

    def hash
      @name.hash
    end

    IEEE_754_HALF_16 = new("IEEE_754_HALF_16", 1, 5, 10).freeze
    BFLOAT_16 = new("BFLOAT_16", 1, 8, 7).freeze
    IEEE_754_FLOAT_32 = new("IEEE_754_FLOAT_32", 1, 8, 23).freeze
    IEEE_754_DOUBLE_64 = new("IEEE_754_DOUBLE_64", 1, 11, 52).freeze
    IEEE_754_QUADRUPLE_128 = new("IEEE_754_QUADRUPLE_128", 1, 15, 112).freeze
    IEEE_754_OCTUPLE_256 = new("IEEE_754_OCTUPLE_256", 1, 19, 236).freeze
  end

  class DecimalIntegral
    attr_reader :is_negative, :exponent_value, :mantissa_value, :format

    def initialize(is_negative = false, exponent_value = 0, mantissa_value = 0,
                   format = DecimalFormat::IEEE_754_DOUBLE_64)
      @is_negative = is_negative ? true : false
      @exponent_value = exponent_value
      @mantissa_value = mantissa_value
      @format = format
    end

    def self.from_bits(long_value, format)
      exponent_mask = EntropyUtil.find_maximum_value_representible(format.exponent_bits)
      mantissa_mask = EntropyUtil.find_maximum_value_representible(format.mantissa_bits)
      bits = BitUtil.to_unsigned_64(long_value)
      is_negative = ((bits >> (format.exponent_bits + format.mantissa_bits)) & 1) == 1
      exponent_value = (bits >> format.mantissa_bits) & exponent_mask
      mantissa_value = bits & mantissa_mask
      new(is_negative, exponent_value, mantissa_value, format)
    end

    def self.from_long_bits(long_value, format)
      from_bits(long_value, format)
    end

    def self.from_double(double_value)
      bits = [double_value].pack("G").unpack1("Q>")
      from_bits(bits, DecimalFormat::IEEE_754_DOUBLE_64)
    end

    def self.from_float(float_value)
      bits = begin
        [float_value].pack("g").unpack1("L>")
      rescue RangeError
        float_value.negative? ? 0xFF800000 : 0x7F800000
      end
      from_bits(bits, DecimalFormat::IEEE_754_FLOAT_32)
    end

    def negative?
      @is_negative
    end

    def ==(other)
      other.is_a?(DecimalIntegral) &&
        @is_negative == other.is_negative &&
        @exponent_value == other.exponent_value &&
        @mantissa_value == other.mantissa_value &&
        @format == other.format
    end
    alias eql? ==

    def hash
      [@is_negative, @exponent_value, @mantissa_value, @format].hash
    end

    def to_s
      sign = @is_negative ? "-" : "+"
      "Sign: #{sign} Exponent: #{@exponent_value} Mantissa: #{@mantissa_value} Format: #{@format}"
    end

    def inspect
      "DCP::DecimalIntegral(#{to_s})"
    end
  end

  class IntegralDecimal
    attr_reader :decimal_integral, :value

    def initialize(decimal_integral = DecimalIntegral.new)
      @decimal_integral = decimal_integral
      format = decimal_integral.format
      @value =
        if format == DecimalFormat::IEEE_754_DOUBLE_64
          self.class.get_double_value(decimal_integral)
        elsif format == DecimalFormat::IEEE_754_FLOAT_32
          self.class.get_float_value(decimal_integral)
        end
    end

    def self.get_float_value(decimal_integral)
      format = decimal_integral.format
      unless format == DecimalFormat::IEEE_754_FLOAT_32
        raise InvalidArgumentError, "Decoded decimal format does not have a float value."
      end

      raw = 0
      raw |= 1 << (format.mantissa_bits + format.exponent_bits) if decimal_integral.is_negative
      raw |= decimal_integral.exponent_value << format.mantissa_bits
      raw |= decimal_integral.mantissa_value
      [raw & Constants::MASK_32].pack("L>").unpack1("g")
    end

    def self.get_double_value(decimal_integral)
      format = decimal_integral.format
      unless format == DecimalFormat::IEEE_754_DOUBLE_64
        raise InvalidArgumentError, "Decoded decimal format does not have a double value."
      end

      raw = 0
      raw |= 1 << (format.mantissa_bits + format.exponent_bits) if decimal_integral.is_negative
      raw |= decimal_integral.exponent_value << format.mantissa_bits
      raw |= decimal_integral.mantissa_value
      [raw & Constants::MASK_64].pack("Q>").unpack1("G")
    end

    def to_s
      @value.nil? ? @decimal_integral.to_s : @value.to_s
    end

    def inspect
      "DCP::IntegralDecimal(#{@decimal_integral})"
    end

    def ==(other)
      case other
      when IntegralDecimal
        if !@value.nil? && !other.value.nil?
          Decimal.float_equal?(@value, other.value)
        else
          @decimal_integral == other.decimal_integral
        end
      when DecimalIntegral
        @decimal_integral == other
      when Numeric
        !@value.nil? && Decimal.float_equal?(@value, other.to_f)
      else
        false
      end
    end
    alias eql? ==

    def hash
      @decimal_integral.hash
    end
  end

  class Decimal
    attr_reader :decimal_integral

    def initialize(value = 0.0)
      if value.is_a?(DecimalIntegral)
        @decimal_integral = value
      elsif value == true || value == false
        raise InvalidArgumentError, "Unsupported Numeric Object Type."
      elsif value.is_a?(Integer) || value.is_a?(Float)
        @decimal_integral = DecimalIntegral.from_double(value.to_f)
      else
        raise InvalidArgumentError, "Unsupported Numeric Object Type."
      end
    end

    def self.from_double(value)
      new(DecimalIntegral.from_double(value))
    end

    def self.from_float(value)
      new(DecimalIntegral.from_float(value))
    end

    def self.float_equal?(left, right)
      return true if left.nan? && right.nan?
      return false if left.nan? || right.nan?
      return (1.0 / left) == (1.0 / right) if left.zero? && right.zero?

      left == right
    end

    def self.read_from(bit_input_stream, format_arg = nil, format: nil)
      resolved_format = format || format_arg || DecimalFormat::IEEE_754_DOUBLE_64
      is_negative = Boolean.read_from(bit_input_stream).value
      exponent_value = UnsignedInteger.read_from(bit_input_stream, resolved_format.exponent_bits).value
      mantissa_value = UnsignedInteger.read_from(bit_input_stream, resolved_format.mantissa_bits).value
      new(DecimalIntegral.new(is_negative, exponent_value, mantissa_value, resolved_format))
    end

    def format
      @decimal_integral.format
    end

    def value
      IntegralDecimal.new(@decimal_integral).value
    end

    def double_value
      decimal_value = value
      if decimal_value.nil?
        raise InvalidArgumentError, "Decoded decimal format does not have a double value."
      end

      decimal_value
    end

    def write_to(bit_output_stream)
      decimal_integral = @decimal_integral
      format = decimal_integral.format
      Boolean.new(decimal_integral.is_negative).write_to(bit_output_stream)
      UnsignedInteger.new(decimal_integral.exponent_value, format.exponent_bits)
                     .write_to(bit_output_stream)
      UnsignedInteger.new(decimal_integral.mantissa_value, format.mantissa_bits)
                     .write_to(bit_output_stream)
      nil
    end

    def to_s
      IntegralDecimal.new(@decimal_integral).to_s
    end

    def inspect
      "DCP::Decimal(#{@decimal_integral})"
    end

    def ==(other)
      case other
      when Decimal
        @decimal_integral == other.decimal_integral
      when DecimalIntegral
        @decimal_integral == other
      when IntegralDecimal
        IntegralDecimal.new(@decimal_integral) == other
      when Numeric
        decimal_value = IntegralDecimal.new(@decimal_integral).value
        !decimal_value.nil? && Decimal.float_equal?(decimal_value, other.to_f)
      else
        false
      end
    end
    alias eql? ==

    def hash
      @decimal_integral.hash
    end
  end
end
