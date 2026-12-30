# frozen_string_literal: true

require_relative "../../errors"

module DCP
  # Immutable configurable CRC engine for widths 1 through 32 bits.
  #
  # Supports reflected and non-reflected input/output, arbitrary initial value and final XOR.
  # Polynomials may be supplied with or without the implicit top bit (x^width); for example
  # FT8's 14-bit 0x6757 and 0x2757 normalize to the same polynomial.
  class Crc
    MAXIMUM_WIDTH = 32

    attr_reader :width, :polynomial, :initial_value, :xor_out

    def initialize(width, polynomial, initial_value, reflect_input, reflect_output, xor_out)
      unless width.is_a?(Integer) && width >= 1 && width <= MAXIMUM_WIDTH
        raise InvalidArgumentError, "CRC width must be in range 1-32: #{width}"
      end

      mask = width == MAXIMUM_WIDTH ? 0xFFFFFFFF : (1 << width) - 1
      unless polynomial.is_a?(Integer) && polynomial >= 0
        raise InvalidArgumentError, "CRC polynomial must be non-negative: #{polynomial}"
      end

      high_bits = polynomial & ~mask
      implicit_top_bit = 1 << width
      if high_bits != 0 && high_bits != implicit_top_bit
        raise InvalidArgumentError,
              format("CRC polynomial exceeds width %d (full top bit allowed): 0x%x", width, polynomial)
      end

      normalized_polynomial = polynomial & mask
      raise InvalidArgumentError, "CRC polynomial must not be zero." if normalized_polynomial.zero?

      validate_value(initial_value, width, mask, "Initial value")
      validate_value(xor_out, width, mask, "XOR out")

      @width = width
      @mask = mask
      @polynomial = normalized_polynomial
      @initial_value = initial_value
      @reflect_input = reflect_input ? true : false
      @reflect_output = reflect_output ? true : false
      @xor_out = xor_out
      freeze
    end

    def self.of(width, polynomial, initial_value, reflect_input, reflect_output, xor_out)
      new(width, polynomial, initial_value, reflect_input, reflect_output, xor_out)
    end

    # Standard CRC-32/ISO-HDLC (IEEE) used by PNG and many container formats.
    def self.crc32
      new(32, 0x04C11DB7, 0xFFFFFFFF, true, true, 0xFFFFFFFF)
    end

    # FT8/FT4 CRC-14 with polynomial 0x6757 (normalized low 14 bits 0x2757).
    def self.ft8
      new(14, 0x6757, 0, false, false, 0)
    end

    def reflect_input?
      @reflect_input
    end
    alias reflect_input reflect_input?

    def reflect_output?
      @reflect_output
    end
    alias reflect_output reflect_output?

    def compute(data, offset = 0, length = nil)
      raise InvalidArgumentError, "Data must not be null." if data.nil?
      raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)

      size = data.bytesize
      if length.nil?
        if offset < 0 || offset > size
          raise IndexOutOfBoundsError,
                "Invalid CRC range. Offset: #{offset} Length: #{size} Size: #{size}"
        end
        length = size - offset
      end
      if offset < 0 || length < 0 || offset > size - length
        raise IndexOutOfBoundsError,
              "Invalid CRC range. Offset: #{offset} Length: #{length} Size: #{size}"
      end

      crc = @initial_value
      bytes = data.b
      length.times do |index|
        current = bytes.getbyte(offset + index)
        current = reverse_bits(current, 8) if @reflect_input
        (8 - 1).downto(0) do |bit|
          input_bit = (current >> bit) & 1
          top_bit = (crc >> (@width - 1)) & 1
          crc = (crc << 1) & @mask
          crc ^= @polynomial if (top_bit ^ input_bit) != 0
        end
      end
      crc = reverse_bits(crc, @width) if @reflect_output
      (crc ^ @xor_out) & @mask
    end

    # Computes the CRC over the first bit_length bits in MSB-first order.
    def compute_bits(data, bit_length)
      raise InvalidArgumentError, "Data must not be null." if data.nil?
      raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)
      unless bit_length.is_a?(Integer) && bit_length >= 0 && bit_length <= data.bytesize * 8
        raise InvalidArgumentError,
              "Invalid CRC bit length. Bits: #{bit_length} Bytes: #{data.bytesize}"
      end

      crc = @initial_value
      bytes = data.b
      bit_length.times do |bit_index|
        byte_index = bit_index / 8
        bit_in_byte = 7 - (bit_index % 8)
        input_bit = (bytes.getbyte(byte_index) >> bit_in_byte) & 1
        top_bit = (crc >> (@width - 1)) & 1
        crc = (crc << 1) & @mask
        crc ^= @polynomial if (top_bit ^ input_bit) != 0
      end
      (crc ^ @xor_out) & @mask
    end

    def ==(other)
      other.is_a?(Crc) &&
        @width == other.width &&
        @polynomial == other.polynomial &&
        @initial_value == other.initial_value &&
        @reflect_input == other.reflect_input? &&
        @reflect_output == other.reflect_output? &&
        @xor_out == other.xor_out
    end
    alias eql? ==

    def hash
      [self.class, @width, @polynomial, @initial_value, @reflect_input, @reflect_output, @xor_out].hash
    end

    def to_s
      format(
        "Crc(width=%d, polynomial=0x%x, initial_value=0x%x, reflect_input=%s, " \
        "reflect_output=%s, xor_out=0x%x)",
        @width, @polynomial, @initial_value, @reflect_input, @reflect_output, @xor_out
      )
    end
    alias inspect to_s

    private

    def validate_value(value, width, mask, name)
      return if value.is_a?(Integer) && value >= 0 && (value & ~mask).zero?

      raise InvalidArgumentError, "#{name} does not fit in #{width} bits: #{value}"
    end

    def reverse_bits(value, bits)
      result = 0
      bits.times do |index|
        result = (result << 1) | ((value >> index) & 1)
      end
      result
    end
  end
end
