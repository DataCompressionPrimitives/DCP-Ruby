# frozen_string_literal: true

require "dcp"
require_relative "support"
require_relative "png_decoder"
require_relative "png_writer"

module DCP
  module Examples
    PngDecodingSummary = Struct.new(:width, :height, :png_bytes, :pixels_match, keyword_init: true)

    class PngDecodingExample
      def self.sample_image(width, height)
        unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive?
          raise InvalidArgumentError, "Invalid RGB image dimensions."
        end
        pixels = Array.new(width * height)
        x_scale = [1, width - 1].max
        y_scale = [1, height - 1].max
        diagonal_scale = [1, width + height - 2].max
        height.times do |y|
          width.times do |x|
            red = (x * 255) / x_scale
            green = (y * 255) / y_scale
            blue = ((x + y) * 255) / diagonal_scale
            pixels[(y * width) + x] = (red << 16) | (green << 8) | blue
          end
        end
        pixels
      end

      def self.run
        width = 16
        height = 12
        pixels = sample_image(width, height)
        png = PngWriter.write_rgb(width, height, pixels, [0, 1, 2, 3, 4])
        decoded = PngDecoder.decode(png)
        pixels_match = decoded.width == width && decoded.height == height
        if pixels_match
          pixels.each_with_index do |pixel, index|
            next if (decoded.argb[index] & 0xFFFFFF) == pixel

            pixels_match = false
            break
          end
        end
        PngDecodingSummary.new(
          width: decoded.width,
          height: decoded.height,
          png_bytes: png.bytesize,
          pixels_match: pixels_match
        )
      end
    end
  end
end
