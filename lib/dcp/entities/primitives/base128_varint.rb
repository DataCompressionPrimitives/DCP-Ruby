# frozen_string_literal: true

module DCP
  class Base128Varint
    attr_reader :value

    def initialize(value, signed = false)
      @value = BitUtil.to_signed_64(value)
      @signed = signed ? true : false
    end

    def self.write_unsigned(bit_output_stream, value)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      remaining = BitUtil.to_unsigned_64(value)
      while (remaining & ~0x7F) != 0
        bit_output_stream.write_byte((remaining & 0x7F) | 0x80)
        remaining >>= 7
      end
      bit_output_stream.write_byte(remaining)
      nil
    end

    def self.read_unsigned(bit_input_stream)
      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      result = 0
      shift = 0
      while shift <= 63
        current = bit_input_stream.read_byte & 0xFF
        if shift == 63
          unless (current & 0x7E).zero?
            raise InvalidArgumentError, "Base-128 varint overflows 64 bits."
          end
          result |= (current & 1) << 63
        else
          result |= (current & 0x7F) << shift
        end
        return BitUtil.to_signed_64(result) if (current & 0x80).zero?

        shift += 7
      end
      raise InvalidArgumentError, "Base-128 varint is too long."
    end

    def self.write_signed(bit_output_stream, value)
      write_unsigned(bit_output_stream, ZigZagUtil.zigzag_encode(BitUtil.to_signed_64(value)))
    end

    def self.read_signed(bit_input_stream)
      ZigZagUtil.zigzag_decode(read_unsigned(bit_input_stream))
    end

    def self.of_unsigned(value)
      new(BitUtil.to_signed_64(value), false)
    end

    def self.of_signed(value)
      new(BitUtil.to_signed_64(value), true)
    end

    def is_signed
      @signed
    end
    alias signed? is_signed

    def read_from(bit_input_stream)
      value = @signed ? self.class.read_signed(bit_input_stream) : self.class.read_unsigned(bit_input_stream)
      self.class.new(value, @signed)
    end

    def write_to(bit_output_stream)
      if @signed
        self.class.write_signed(bit_output_stream, @value)
      else
        self.class.write_unsigned(bit_output_stream, @value)
      end
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      factory = @signed ? "of_signed" : "of_unsigned"
      "DCP::Base128Varint.#{factory}(#{@value})"
    end

    def ==(other)
      case other
      when Base128Varint
        @value == other.value && @signed == other.is_signed
      when Numeric
        @value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      [@value, @signed].hash
    end
  end
end
