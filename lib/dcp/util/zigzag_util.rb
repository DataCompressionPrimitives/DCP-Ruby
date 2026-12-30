# frozen_string_literal: true

module DCP
  module ZigZagUtil
    module_function

    def zigzag_encode(value, bit_width = 64)
      validate_width(bit_width)
      mask = (1 << bit_width) - 1
      unsigned = value & mask
      signed = unsigned >= (1 << (bit_width - 1)) ? unsigned - (1 << bit_width) : unsigned
      ((signed << 1) ^ (signed >> (bit_width - 1))) & mask
    end

    def zigzag_decode(encoded_value, bit_width = 64)
      validate_width(bit_width)
      mask = (1 << bit_width) - 1
      encoded = encoded_value & mask
      (encoded >> 1) ^ -(encoded & 1)
    end

    def zigzag_order(size)
      raise InvalidArgumentError, "Matrix size must be positive: #{size}" if size < 1

      order = []
      (0..(2 * (size - 1))).each do |diagonal|
        low = [0, diagonal - (size - 1)].max
        high = [diagonal, size - 1].min
        xs = diagonal.even? ? (low..high) : high.downto(low)
        xs.each do |x|
          y = diagonal - x
          order << (y * size + x)
        end
      end
      order
    end

    def validate_width(bit_width)
      raise InvalidArgumentError, "Bit width must be 32 or 64. Width: #{bit_width}" unless [32, 64].include?(bit_width)
    end
    private_class_method :validate_width
  end
end
