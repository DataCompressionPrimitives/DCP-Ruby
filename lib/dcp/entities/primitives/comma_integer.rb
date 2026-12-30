# frozen_string_literal: true

module DCP
  class CommaInteger
    LONG_MAX = (1 << 63) - 1

    attr_reader :value, :chunk_size_in_bits

    def initialize(value = 0, chunk_size_in_bits = 2)
      self.class.validate_value(value)
      self.class.validate_chunk_size(chunk_size_in_bits)
      @value = value
      @chunk_size_in_bits = chunk_size_in_bits
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.validate_chunk_size(chunk_size_in_bits)
      return if chunk_size_in_bits >= 1 && chunk_size_in_bits <= 63

      raise InvalidArgumentError,
            "Chunk size must be in range 1-63. ChunkSize: #{chunk_size_in_bits}"
    end

    def self.comma_value(chunk_size_in_bits)
      (1 << chunk_size_in_bits) - 1
    end

    def self.number_of_digits(value, base)
      digits = 0
      remaining = value
      while remaining > 0
        remaining /= base
        digits += 1
      end
      digits
    end

    def self.size_in_bits_for_value(value, chunk_size_in_bits = 2)
      validate_value(value)
      validate_chunk_size(chunk_size_in_bits)
      return value + 1 if chunk_size_in_bits == 1

      base = comma_value(chunk_size_in_bits)
      digits = number_of_digits(value, base)
      (digits + 1) * chunk_size_in_bits
    end

    def self.read_from(bit_input_stream, chunk_size_in_bits = 2)
      validate_chunk_size(chunk_size_in_bits)
      if chunk_size_in_bits == 1
        count = 0
        while !bit_input_stream.read_bit.true?
          count += 1
          raise InvalidArgumentError, "Comma value out of range." if count > LONG_MAX
        end
        return new(count, chunk_size_in_bits)
      end

      comma = comma_value(chunk_size_in_bits)
      base = comma
      value = 0
      loop do
        chunk = BitUtil.read_unsigned_long(bit_input_stream, chunk_size_in_bits)
        break if chunk == comma
        if value > (LONG_MAX - chunk) / base
          raise InvalidArgumentError, "Comma decoded value out of range."
        end

        value = value * base + chunk
      end
      new(value, chunk_size_in_bits)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @chunk_size_in_bits)
    end

    def write_to(bit_output_stream)
      if @chunk_size_in_bits == 1
        @value.times { bit_output_stream.write_bit(Bit::FALSE) }
        bit_output_stream.write_bit(Bit::TRUE)
        return nil
      end

      comma = self.class.comma_value(@chunk_size_in_bits)
      base = comma
      if @value.zero?
        BitUtil.write_unsigned_long(bit_output_stream, comma, @chunk_size_in_bits)
        return nil
      end

      remaining = @value
      digits = Array.new(self.class.number_of_digits(@value, base), 0)
      digits.each_index do |digit_index|
        digits[digit_index] = remaining % base
        remaining /= base
      end
      digits.reverse_each do |digit|
        BitUtil.write_unsigned_long(bit_output_stream, digit, @chunk_size_in_bits)
      end
      BitUtil.write_unsigned_long(bit_output_stream, comma, @chunk_size_in_bits)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::CommaInteger(#{@value}, #{@chunk_size_in_bits})"
    end

    def ==(other)
      case other
      when CommaInteger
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
