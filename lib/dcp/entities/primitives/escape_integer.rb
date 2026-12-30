# frozen_string_literal: true

module DCP
  class EscapeInteger
    LONG_MAX = (1 << 63) - 1

    attr_reader :value, :block_bits

    def initialize(value = 0, block_bits = nil, *extra_block_bits, **kwargs)
      value = kwargs[:value] if kwargs.key?(:value)
      block_bits = kwargs[:block_bits] if kwargs.key?(:block_bits)
      self.class.validate_value(value)
      resolved = self.class.resolve_block_bits(block_bits, extra_block_bits)
      @value = value
      @block_bits = resolved
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.resolve_block_bits(block_bits, extra_block_bits)
      resolved =
        if block_bits.nil?
          extra_block_bits.dup
        elsif block_bits.is_a?(Integer)
          [block_bits] + extra_block_bits
        else
          block_bits.to_a + extra_block_bits
        end
      raise InvalidArgumentError, "At least one block width is required." if resolved.empty?

      resolved.each do |bits|
        unless bits.is_a?(Integer) && bits >= 1 && bits <= 63
          raise InvalidArgumentError, "Block width must be in range 1-63. Width: #{bits}"
        end
      end
      resolved.freeze
    end

    def self.size_in_bits_for_value(value, block_bits = nil, *extra_block_bits, **kwargs)
      value = kwargs[:value] if kwargs.key?(:value)
      block_bits = kwargs[:block_bits] if kwargs.key?(:block_bits)
      validate_value(value)
      resolved = resolve_block_bits(block_bits, extra_block_bits)
      remaining = value
      total_bits = 0
      resolved.each_with_index do |bits, block_index|
        max_value = (1 << bits) - 1
        last_block = block_index == resolved.length - 1
        max_data = last_block ? max_value : max_value - 1
        total_bits += bits
        return total_bits if remaining <= max_data
        raise InvalidArgumentError, "Value too large for configured Escape blocks." if last_block

        remaining -= max_value
      end
      raise InvalidArgumentError, "Value too large for configured Escape blocks."
    end

    def self.read_from(bit_input_stream, block_bits = nil, *extra_block_bits, **kwargs)
      block_bits = kwargs[:block_bits] if kwargs.key?(:block_bits)
      resolved = resolve_block_bits(block_bits, extra_block_bits)
      minimum_value = 0
      resolved.each_with_index do |bits, block_index|
        max_value = (1 << bits) - 1
        last_block = block_index == resolved.length - 1
        chunk = BitUtil.read_unsigned_long(bit_input_stream, bits)
        if !last_block && chunk == max_value
          if max_value > LONG_MAX - minimum_value
            raise InvalidArgumentError, "Escape decoded value out of range."
          end
          minimum_value += max_value
          next
        end
        if chunk > LONG_MAX - minimum_value
          raise InvalidArgumentError, "Escape decoded value out of range."
        end
        return new(minimum_value + chunk, resolved)
      end
      raise InvalidArgumentError, "Escape code did not terminate within configured blocks."
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @block_bits)
    end

    def write_to(bit_output_stream)
      remaining = @value
      @block_bits.each_with_index do |bits, block_index|
        max_value = (1 << bits) - 1
        last_block = block_index == @block_bits.length - 1
        max_data = last_block ? max_value : max_value - 1
        if remaining <= max_data
          BitUtil.write_unsigned_long(bit_output_stream, remaining, bits)
          return nil
        end
        BitUtil.write_unsigned_long(bit_output_stream, max_value, bits)
        remaining -= max_value
      end
      raise InvalidArgumentError, "Value too large for configured Escape blocks."
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::EscapeInteger(#{@value}, #{@block_bits.inspect})"
    end

    def ==(other)
      case other
      when EscapeInteger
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
