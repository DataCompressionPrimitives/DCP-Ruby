# frozen_string_literal: true

module DCP
  class TabooInteger
    LONG_MAX = (1 << 63) - 1

    attr_reader :value, :taboo_pattern

    def initialize(value = 0, taboo_pattern = nil, base: nil, **kwargs)
      value = kwargs[:value] if kwargs.key?(:value)
      taboo_pattern = kwargs[:taboo_pattern] if kwargs.key?(:taboo_pattern)
      pattern = self.class.resolve_taboo_pattern(taboo_pattern, base)
      self.class.validate_value(value)
      @value = value
      @taboo_pattern = pattern
    end

    def self.resolve_taboo_pattern(taboo_pattern, base)
      if !taboo_pattern.nil? && !base.nil?
        raise InvalidArgumentError, "Specify either taboo_pattern or base, not both."
      end

      raw = taboo_pattern.nil? ? base : taboo_pattern
      raw = 2 if raw.nil?
      pattern =
        if raw.is_a?(UnsignedInteger)
          raw
        else
          size = EntropyUtil.find_size_of_bits_to_hold(raw)
          UnsignedInteger.new(raw, size)
        end
      if pattern.size_in_bits < 1
        raise InvalidArgumentError,
              "Taboo pattern must have at least one bit. Size: #{pattern.size_in_bits}"
      end

      pattern
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.number_of_digits_for(value, base)
      return 0 if value.zero?

      base_val = 1
      next_pow = base
      digits = 1
      loop do
        break if next_pow > LONG_MAX - base_val || value < base_val + next_pow

        base_val += next_pow
        digits += 1
        break if next_pow > LONG_MAX / base

        next_pow *= base
      end
      digits
    end

    def self.size_in_bits_for_value(value, taboo_pattern = nil, base: nil, **kwargs)
      value = kwargs[:value] if kwargs.key?(:value)
      taboo_pattern = kwargs[:taboo_pattern] if kwargs.key?(:taboo_pattern)
      pattern = resolve_taboo_pattern(taboo_pattern, base)
      validate_value(value)
      n = pattern.size_in_bits
      return n if value.zero?
      return value + 1 if n == 1

      base_value = (1 << n) - 1
      digits = number_of_digits_for(value, base_value)
      (digits + 1) * n
    end

    def self.read_from(bit_input_stream, taboo_pattern = nil, base: nil, **kwargs)
      taboo_pattern = kwargs[:taboo_pattern] if kwargs.key?(:taboo_pattern)
      pattern = resolve_taboo_pattern(taboo_pattern, base)
      n = pattern.size_in_bits
      taboo = pattern.value
      if n == 1
        count = 0
        while bit_input_stream.read_bit.to_i != taboo
          count += 1
          raise InvalidArgumentError, "Taboo value out of range." if count > LONG_MAX
        end
        return new(count, pattern)
      end

      base_value = (1 << n) - 1
      value = 0
      base_val = 0
      power = 1
      loop do
        chunk = BitUtil.read_unsigned_long(bit_input_stream, n)
        break if chunk == taboo

        digit = chunk > taboo ? chunk - 1 : chunk
        if value > LONG_MAX / base_value
          raise InvalidArgumentError, "Value too large to decode."
        end
        product = value * base_value
        if digit > LONG_MAX - product
          raise InvalidArgumentError, "Value too large to decode."
        end
        value = product + digit
        if power > LONG_MAX - base_val
          raise InvalidArgumentError, "Value too large to decode."
        end
        base_val += power
        power = if power > LONG_MAX / base_value
                  LONG_MAX
                else
                  power * base_value
                end
      end
      if base_val > LONG_MAX - value
        raise InvalidArgumentError, "Value too large to decode."
      end

      new(value + base_val, pattern)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @taboo_pattern)
    end

    def write_to(bit_output_stream)
      n = @taboo_pattern.size_in_bits
      taboo = @taboo_pattern.value
      if n == 1
        forbidden_bit = taboo == 1
        @value.times do
          bit_output_stream.write_bit(forbidden_bit ? Bit::FALSE : Bit::TRUE)
        end
        bit_output_stream.write_bit(forbidden_bit ? Bit::TRUE : Bit::FALSE)
        return nil
      end
      if @value.zero?
        @taboo_pattern.write_to(bit_output_stream)
        return nil
      end

      base_value = (1 << n) - 1
      digits = self.class.number_of_digits_for(@value, base_value)
      base_val = 1
      next_pow = base_value
      (1...digits).each do |index|
        base_val += next_pow
        next_pow *= base_value if index + 1 < digits
      end
      remaining = @value - base_val
      digit_values = Array.new(digits, 0)
      digits.times do |index|
        digit_values[index] = remaining % base_value
        remaining /= base_value
      end
      digit_values.reverse_each do |digit|
        code = digit >= taboo ? digit + 1 : digit
        BitUtil.write_unsigned_long(bit_output_stream, code, n)
      end
      @taboo_pattern.write_to(bit_output_stream)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::TabooInteger(#{@value}, #{@taboo_pattern.inspect})"
    end

    def ==(other)
      case other
      when TabooInteger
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
