# frozen_string_literal: true

require "dcp"
require_relative "support"
require_relative "jpeg_encoder"

module DCP
  module Examples
    JpegEncodingSummary = Struct.new(:width, :height, :jpeg_bytes, :raw_bytes, keyword_init: true)

    class JpegEncodingExample
      def self.sample_grayscale(width, height)
        unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive?
          raise InvalidArgumentError, "Invalid grayscale image dimensions."
        end
        pixels = Array.new(width * height)
        height.times do |y|
          width.times do |x|
            dx = x - (width / 2)
            dy = y - (height / 2)
            circle = (dx * dx) + (dy * dy) < 64 ? 80 : 0
            value = 60 + ((x * 160) / width) + ((y * 60) / height) + circle
            pixels[(y * width) + x] = [[0, value].max, 255].min
          end
        end
        pixels
      end

      def self.run
        width = 64
        height = 48
        pixels = sample_grayscale(width, height)
        jpeg = JpegEncoder.encode(width, height, pixels)
        JpegEncodingSummary.new(
          width: width,
          height: height,
          jpeg_bytes: jpeg.bytesize,
          raw_bytes: pixels.length
        )
      end
    end
  end
end
