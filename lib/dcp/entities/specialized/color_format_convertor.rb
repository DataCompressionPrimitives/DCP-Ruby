# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module ColorFormatConvertor
    module_function

    def rgb_to_ycbcr(rgb)
      if rgb.nil? || (rgb.bytesize % 3) != 0
        raise InvalidArgumentError, "RGB data length must be a multiple of 3."
      end

      result = Array.new(rgb.bytesize, 0)
      index = 0
      while index < rgb.bytesize
        red = rgb.getbyte(index) & 0xFF
        green = rgb.getbyte(index + 1) & 0xFF
        blue = rgb.getbyte(index + 2) & 0xFF
        y = 0.299 * red + 0.587 * green + 0.114 * blue
        cb = 128.0 - 0.168736 * red - 0.331264 * green + 0.5 * blue
        cr = 128.0 + 0.5 * red - 0.418688 * green - 0.081312 * blue
        result[index] = clamp(round_half_up(y))
        result[index + 1] = clamp(round_half_up(cb))
        result[index + 2] = clamp(round_half_up(cr))
        index += 3
      end
      result.pack("C*")
    end

    def ycbcr_to_rgb(ycbcr)
      if ycbcr.nil? || (ycbcr.bytesize % 3) != 0
        raise InvalidArgumentError, "YCbCr data length must be a multiple of 3."
      end

      result = Array.new(ycbcr.bytesize, 0)
      index = 0
      while index < ycbcr.bytesize
        y = (ycbcr.getbyte(index) & 0xFF).to_f
        cb = (ycbcr.getbyte(index + 1) & 0xFF) - 128.0
        cr = (ycbcr.getbyte(index + 2) & 0xFF) - 128.0
        red = y + 1.402 * cr
        green = y - 0.344136 * cb - 0.714136 * cr
        blue = y + 1.772 * cb
        result[index] = clamp(round_half_up(red))
        result[index + 1] = clamp(round_half_up(green))
        result[index + 2] = clamp(round_half_up(blue))
        index += 3
      end
      result.pack("C*")
    end

    def rgb_to_grayscale(rgb)
      if rgb.nil? || (rgb.bytesize % 3) != 0
        raise InvalidArgumentError, "RGB data length must be a multiple of 3."
      end

      gray = Array.new(rgb.bytesize / 3, 0)
      gray.length.times do |pixel|
        red = rgb.getbyte(pixel * 3) & 0xFF
        green = rgb.getbyte(pixel * 3 + 1) & 0xFF
        blue = rgb.getbyte(pixel * 3 + 2) & 0xFF
        gray[pixel] = clamp(round_half_up(0.299 * red + 0.587 * green + 0.114 * blue))
      end
      gray.pack("C*")
    end

    def clamp(value)
      return 0 if value.negative?
      return 255 if value > 255

      value
    end
    private_class_method :clamp

    def round_half_up(value)
      (value + 0.5).floor
    end
    private_class_method :round_half_up
  end
end
