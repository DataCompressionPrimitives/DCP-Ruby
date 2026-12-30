# frozen_string_literal: true

require "dcp"
require "zlib"
require_relative "support"

module DCP
  module Examples
    PngImage = Struct.new(:width, :height, :argb, keyword_init: true)
    Image = PngImage

    class PngDecoder
      SIGNATURE = "\x89PNG\r\n\x1a\n".b.freeze

      def self.decode(png)
        raise InvalidArgumentError, "PNG data is too short." unless png.is_a?(String) && png.bytesize >= 8
        raise InvalidArgumentError, "Invalid PNG signature." unless png.byteslice(0, 8) == SIGNATURE

        width = 0
        height = 0
        color_type = -1
        idat = String.new(encoding: Encoding::BINARY)
        position = 8
        seen_iend = false
        while position + 12 <= png.bytesize
          length = png.byteslice(position, 4).unpack1("N")
          raise InvalidArgumentError, "PNG chunk length out of range." if length > png.bytesize - position - 12

          chunk_type = png.byteslice(position + 4, 4)
          data_start = position + 8
          case chunk_type
          when "IHDR".b
            raise InvalidArgumentError, "Invalid IHDR length." unless length == 13

            width = png.byteslice(data_start, 4).unpack1("N")
            height = png.byteslice(data_start + 4, 4).unpack1("N")
            bit_depth = png.getbyte(data_start + 8)
            color_type = png.getbyte(data_start + 9)
            compression = png.getbyte(data_start + 10)
            filter_method = png.getbyte(data_start + 11)
            interlace = png.getbyte(data_start + 12)
            unless width.positive? && height.positive? && bit_depth == 8 &&
                   compression.zero? && filter_method.zero? && interlace.zero?
              raise InvalidArgumentError, "Unsupported PNG header."
            end
            unless [0, 2, 6].include?(color_type)
              raise InvalidArgumentError, "Unsupported PNG color type: #{color_type}"
            end
          when "IDAT".b
            idat << png.byteslice(data_start, length)
          end

          stored_crc = png.byteslice(data_start + length, 4).unpack1("N")
          computed_crc = Crc.crc32.compute(png.byteslice(position + 4, 4 + length))
          raise InvalidArgumentError, "PNG chunk CRC mismatch." unless computed_crc == stored_crc

          if chunk_type == "IEND".b
            seen_iend = true
            break
          end
          position += 12 + length
        end

        raise InvalidArgumentError, "PNG missing IHDR." if width.zero? || height.zero?
        raise InvalidArgumentError, "PNG missing IEND." unless seen_iend

        channels = case color_type
                   when 0 then 1
                   when 2 then 3
                   else 4
                   end
        scanline_bytes = width * channels
        inflated = inflate(idat, height * (scanline_bytes + 1))
        pixels = "\x00".b * (height * scanline_bytes)

        height.times do |y|
          source = y * (scanline_bytes + 1)
          filter_type = inflated.getbyte(source)
          row_start = y * scanline_bytes
          scanline_bytes.times do |x|
            value = inflated.getbyte(source + 1 + x)
            left = x >= channels ? pixels.getbyte(row_start + x - channels) : 0
            up = y.positive? ? pixels.getbyte(row_start - scanline_bytes + x) : 0
            up_left = x >= channels && y.positive? ? pixels.getbyte(row_start - scanline_bytes + x - channels) : 0
            begin
              pixels.setbyte(row_start + x, PredictiveFilter.decode(filter_type, value, left, up, up_left))
            rescue InvalidArgumentError
              raise InvalidArgumentError, "Unsupported PNG scanline filter: #{filter_type}"
            end
          end
        end

        argb = Array.new(width * height)
        argb.length.times do |index|
          argb[index] =
            if channels == 1
              gray = pixels.getbyte(index)
              0xFF000000 | (gray << 16) | (gray << 8) | gray
            elsif channels == 3
              p = index * 3
              0xFF000000 | (pixels.getbyte(p) << 16) | (pixels.getbyte(p + 1) << 8) | pixels.getbyte(p + 2)
            else
              p = index * 4
              (pixels.getbyte(p + 3) << 24) | (pixels.getbyte(p) << 16) |
                (pixels.getbyte(p + 1) << 8) | pixels.getbyte(p + 2)
            end
        end
        PngImage.new(width: width, height: height, argb: argb)
      end

      def self.inflate(compressed, expected_size)
        inflated = begin
          Zlib::Inflate.inflate(compressed)
        rescue Zlib::Error
          raise InvalidArgumentError, "Invalid PNG DEFLATE stream."
        end
        raise InvalidArgumentError, "PNG inflated size mismatch." unless inflated.bytesize == expected_size

        inflated.b
      end
      private_class_method :inflate
    end

    def self.decode_png(png)
      PngDecoder.decode(png)
    end
  end
end
