# frozen_string_literal: true

require "dcp"
require "zlib"
require_relative "support"

module DCP
  module Examples
    class PngWriter
      SIGNATURE = "\x89PNG\r\n\x1a\n".b.freeze

      def self.write_rgb(width, height, rgb, row_filters = nil)
        validate_image(width, height, rgb)
        filters = normalize_filters(row_filters)

        png = +SIGNATURE
        ihdr = [width, height, 8, 2, 0, 0, 0].pack("NNCCCCC")
        write_chunk(png, "IHDR".b, ihdr)

        raw = String.new(encoding: Encoding::BINARY, capacity: height * (1 + (width * 3)))
        height.times do |y|
          filter_type = filters[y % filters.length]
          raw << filter_type
          width.times do |x|
            pixel = rgb[(y * width) + x]
            red = (pixel >> 16) & 0xFF
            green = (pixel >> 8) & 0xFF
            blue = pixel & 0xFF
            left = x.positive? ? rgb[(y * width) + x - 1] : 0
            up = y.positive? ? rgb[((y - 1) * width) + x] : 0
            up_left = x.positive? && y.positive? ? rgb[((y - 1) * width) + x - 1] : 0
            raw << PredictiveFilter.encode(filter_type, red, (left >> 16) & 0xFF, (up >> 16) & 0xFF,
                                           (up_left >> 16) & 0xFF)
            raw << PredictiveFilter.encode(filter_type, green, (left >> 8) & 0xFF, (up >> 8) & 0xFF,
                                           (up_left >> 8) & 0xFF)
            raw << PredictiveFilter.encode(filter_type, blue, left & 0xFF, up & 0xFF, up_left & 0xFF)
          end
        end

        compressed = begin
          Zlib::Deflate.deflate(raw)
        rescue Zlib::Error
          raise InvalidArgumentError, "PNG DEFLATE failed."
        end
        write_chunk(png, "IDAT".b, compressed)
        write_chunk(png, "IEND".b, "".b)
        png
      end

      def self.validate_image(width, height, rgb)
        unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive?
          raise InvalidArgumentError, "Invalid RGB image dimensions."
        end
        unless rgb.is_a?(Array) && rgb.length == width * height
          raise InvalidArgumentError, "Invalid RGB image dimensions."
        end
        unless rgb.all? { |pixel| pixel.is_a?(Integer) && pixel.between?(0, 0xFFFFFF) }
          raise InvalidArgumentError, "Invalid RGB pixel value."
        end
      end
      private_class_method :validate_image

      def self.normalize_filters(row_filters)
        return [0] if row_filters.nil?
        raise InvalidArgumentError, "Row filters must be an Array." unless row_filters.is_a?(Array)
        return [0] if row_filters.empty?

        row_filters.each do |filter|
          unless filter.is_a?(Integer) && filter.between?(0, 4)
            raise InvalidArgumentError, "Unsupported PNG scanline filter: #{filter}"
          end
        end
        row_filters
      end
      private_class_method :normalize_filters

      def self.write_chunk(png, chunk_type, data)
        png << [data.bytesize].pack("N")
        png << chunk_type
        png << data
        png << [Crc.crc32.compute(chunk_type + data)].pack("N")
      end
      private_class_method :write_chunk
    end

    def self.write_png_rgb(width, height, rgb, row_filters = nil)
      PngWriter.write_rgb(width, height, rgb, row_filters)
    end
  end
end
