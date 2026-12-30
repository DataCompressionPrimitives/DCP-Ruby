# frozen_string_literal: true

module DCP
  class DecimalNumber
    INT32_MIN = -(1 << 31)
    INT32_MAX = (1 << 31) - 1

    attr_reader :unscaled_value, :scale

    def initialize(unscaled_value, scale)
      if scale < INT32_MIN || scale > INT32_MAX
        raise InvalidArgumentError, "Scale out of range. Scale: #{scale}"
      end

      @unscaled_value = unscaled_value
      @scale = scale
    end

    def self.zero
      new(0, 0)
    end

    def self.all_ascii_digits?(text)
      text.each_char.all? { |char| char >= "0" && char <= "9" }
    end
    private_class_method :all_ascii_digits?

    def self.parse_exponent(text, full_text)
      raise InvalidArgumentError, "Invalid decimal exponent: #{full_text}" if text.empty?

      sign = 1
      digits = text
      if digits[0] == "+" || digits[0] == "-"
        sign = -1 if digits[0] == "-"
        digits = digits[1..]
      end
      if digits.empty? || !all_ascii_digits?(digits)
        raise InvalidArgumentError, "Invalid decimal exponent: #{full_text}"
      end

      exponent = digits.to_i * sign
      if exponent < INT32_MIN || exponent > INT32_MAX
        raise InvalidArgumentError, "Invalid decimal exponent: #{full_text}"
      end
      exponent
    end
    private_class_method :parse_exponent

    def self.parse(text)
      trimmed = text.strip
      raise InvalidArgumentError, "Decimal value must not be empty." if trimmed.empty?

      sign_negative = false
      rest = trimmed
      if rest.start_with?("-")
        sign_negative = true
        rest = rest[1..]
      elsif rest.start_with?("+")
        rest = rest[1..]
      end
      exponent = 0
      exponent_index = rest.index(/[eE]/)
      if exponent_index
        exponent_text = rest[(exponent_index + 1)..] || ""
        rest = rest[0...exponent_index]
        exponent = parse_exponent(exponent_text, text)
      end
      dot_index = rest.index(".")
      if dot_index
        integer_part = rest[0...dot_index]
        fraction_part = rest[(dot_index + 1)..] || ""
      else
        integer_part = rest
        fraction_part = ""
      end
      if integer_part.empty? && fraction_part.empty?
        raise InvalidArgumentError, "Invalid decimal value: #{text}"
      end
      unless all_ascii_digits?(integer_part) && all_ascii_digits?(fraction_part)
        raise InvalidArgumentError, "Invalid decimal value: #{text}"
      end

      digits = integer_part + fraction_part
      digits = "0" if digits.empty?
      magnitude = digits.to_i
      unscaled_value = sign_negative ? -magnitude : magnitude
      scale = fraction_part.length - exponent
      new(unscaled_value, scale)
    end

    def self.from_decimal(value)
      if value.respond_to?(:finite?) && !value.finite?
        raise InvalidArgumentError, "Invalid decimal value: #{value}"
      end

      parse(value.to_s)
    end

    def to_plain_string
      negative = @unscaled_value.negative?
      digits = @unscaled_value.abs.to_s
      sign_prefix = negative ? "-" : ""
      return "#{sign_prefix}#{digits}" if @scale.zero?
      return "#{sign_prefix}#{digits}#{'0' * -@scale}" if @scale.negative?

      if digits.length <= @scale
        zeros = "0" * (@scale - digits.length)
        "#{sign_prefix}0.#{zeros}#{digits}"
      else
        split = digits.length - @scale
        "#{sign_prefix}#{digits[0...split]}.#{digits[split..]}"
      end
    end

    def to_rational
      if @scale >= 0
        Rational(@unscaled_value, 10**@scale)
      else
        Rational(@unscaled_value * (10**-@scale), 1)
      end
    end

    def to_s
      to_plain_string
    end

    def inspect
      "DCP::DecimalNumber(#{@unscaled_value}, #{@scale})"
    end

    def ==(other)
      case other
      when DecimalNumber
        @unscaled_value == other.unscaled_value && @scale == other.scale
      when Integer
        @scale.zero? && @unscaled_value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      [@unscaled_value, @scale].hash
    end
  end

  class BigDecimal
    attr_reader :value, :value_bits, :scale_bits

    def initialize(value = nil, value_bits = nil, scale_bits = nil)
      if scale_bits.nil?
        raise InvalidArgumentError, "Value must not be null." if value.nil?

        unless value.is_a?(Integer)
          raise InvalidArgumentError, "Scale size must be at least 1. Size: None"
        end
        sizes_value_bits = value
        sizes_scale_bits = value_bits
        value_bits = sizes_value_bits
        scale_bits = sizes_scale_bits
        value = DecimalNumber.zero
      end
      raise InvalidArgumentError, "Value must not be null." if value.nil?

      number =
        case value
        when DecimalNumber
          value
        when String
          DecimalNumber.parse(value)
        when true, false
          raise InvalidArgumentError, "Unsupported decimal value."
        when Integer
          DecimalNumber.new(value, 0)
        else
          raise InvalidArgumentError, "Unsupported decimal value."
        end
      raise InvalidArgumentError, "Value size must be at least 1. Size: #{value_bits}" if value_bits < 1
      raise InvalidArgumentError, "Scale size must be at least 1. Size: #{scale_bits}" if scale_bits < 1

      unscaled_value = number.unscaled_value
      if unscaled_value.abs.bit_length > value_bits - 1
        raise InvalidArgumentError,
              "Unscaled value does not fit in given size. Value: #{unscaled_value} Size: #{value_bits}"
      end
      scale = number.scale
      if scale.abs.bit_length > scale_bits - 1
        raise InvalidArgumentError,
              "Scale does not fit in given size. Scale: #{scale} Size: #{scale_bits}"
      end

      @value = number
      @value_bits = value_bits
      @scale_bits = scale_bits
    end

    def self.with_sizes(value_bits, scale_bits)
      new(DecimalNumber.zero, value_bits, scale_bits)
    end

    def self.read_from(bit_input_stream, value_bits, scale_bits)
      new(DecimalNumber.zero, value_bits, scale_bits)
      unscaled_value = BigInteger.read_from(bit_input_stream, value_bits).value
      scale_value = BigInteger.read_from(bit_input_stream, scale_bits).value
      if scale_value < DecimalNumber::INT32_MIN || scale_value > DecimalNumber::INT32_MAX
        raise InvalidArgumentError, "Decoded scale out of range. Scale: #{scale_value}"
      end

      new(DecimalNumber.new(unscaled_value, scale_value), value_bits, scale_bits)
    end

    def size_in_bits
      @value_bits + @scale_bits
    end

    def write_to(bit_output_stream)
      BigInteger.new(@value.unscaled_value, @value_bits).write_to(bit_output_stream)
      BigInteger.new(@value.scale, @scale_bits).write_to(bit_output_stream)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::BigDecimal(#{@value.inspect}, #{@value_bits}, #{@scale_bits})"
    end

    def ==(other)
      case other
      when BigDecimal
        @value == other.value
      when DecimalNumber
        @value == other
      when Integer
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
