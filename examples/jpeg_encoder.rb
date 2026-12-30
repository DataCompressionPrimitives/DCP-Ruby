# frozen_string_literal: true

require "dcp"
require_relative "support"

module DCP
  module Examples
    class JpegEncoder
      ZIGZAG = ZigZagUtil.zigzag_order(8).freeze
      QUANTIZATION = [
        16, 11, 10, 16, 24, 40, 51, 61,
        12, 12, 14, 19, 26, 58, 60, 55,
        14, 13, 16, 24, 40, 57, 69, 56,
        14, 17, 22, 29, 51, 87, 80, 62,
        18, 22, 37, 56, 68, 109, 103, 77,
        24, 35, 55, 64, 81, 104, 113, 92,
        49, 64, 78, 87, 103, 121, 120, 101,
        72, 92, 95, 98, 112, 100, 103, 99
      ].freeze
      DC_BITS = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0].freeze
      DC_VALUES = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11].freeze
      AC_BITS = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125].freeze
      AC_VALUES = [
        0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
        0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xA1, 0x08, 0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0,
        0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0A, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x25, 0x26, 0x27, 0x28,
        0x29, 0x2A, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
        0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
        0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
        0x8A, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7,
        0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5,
        0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xE1, 0xE2,
        0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8,
        0xF9, 0xFA
      ].freeze

      class JpegBitWriter
        def initialize(output)
          @output = output
          @current = 0
          @bit_count = 0
        end

        def write(value, length)
          (length - 1).downto(0) do |bit|
            @current = (@current << 1) | ((value >> bit) & 1)
            @bit_count += 1
            next unless @bit_count == 8

            emit_byte(@current)
            @current = 0
            @bit_count = 0
          end
        end

        def write_magnitude(value, length)
          return if length.zero?

          encoded = value >= 0 ? value : (value - 1) & ((1 << length) - 1)
          write(encoded, length)
        end

        def finish
          return unless @bit_count.positive?

          padding = 8 - @bit_count
          write((1 << padding) - 1, padding)
        end

        private

        def emit_byte(value)
          byte = value & 0xFF
          @output << byte
          @output << 0x00 if byte == 0xFF
        end
      end

      class << self
        def encode(width, height, pixels)
          validate_image(width, height, pixels)
          out = String.new(encoding: Encoding::BINARY)
          write_marker(out, 0xD8)
          write_app0(out)
          write_dqt(out)
          write_sof0(out, width, height)
          write_dht(out, 0x00, DC_BITS, DC_VALUES)
          write_dht(out, 0x10, AC_BITS, AC_VALUES)
          write_sos(out)

          bits = JpegBitWriter.new(out)
          block = Array.new(64, 0.0)
          coefficients = Array.new(64, 0)
          previous_dc = 0
          (0...height).step(8) do |block_y|
            (0...width).step(8) do |block_x|
              8.times do |y|
                8.times do |x|
                  px = [width - 1, block_x + x].min
                  py = [height - 1, block_y + y].min
                  block[(y * 8) + x] = (pixels[(py * width) + px] & 0xFF) - 128.0
                end
              end
              transformed = DiscreteCosineTransform.forward_2d(block, 8)
              64.times do |natural|
                coefficients[natural] = ScalarQuantizer.quantize(transformed[natural], QUANTIZATION[natural])
              end
              dc = coefficients[0]
              encode_block(bits, dc - previous_dc, coefficients)
              previous_dc = dc
            end
          end
          bits.finish
          write_marker(out, 0xD9)
          out
        end

        private

        def validate_image(width, height, pixels)
          unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive?
            raise InvalidArgumentError, "Invalid grayscale image dimensions."
          end
          unless pixels.is_a?(Array) && pixels.length == width * height
            raise InvalidArgumentError, "Invalid grayscale image dimensions."
          end
          unless pixels.all? { |pixel| pixel.is_a?(Integer) }
            raise InvalidArgumentError, "Invalid grayscale pixel value."
          end
        end

        def build_huffman(bits, values)
          codes = Array.new(256, 0)
          lengths = Array.new(256, 0)
          code = 0
          value_index = 0
          (1..16).each do |length|
            bits[length - 1].times do
              raise InvalidArgumentError, "Invalid Huffman table." if value_index >= values.length

              symbol = values[value_index] & 0xFF
              value_index += 1
              codes[symbol] = code
              lengths[symbol] = length
              code += 1
            end
            code <<= 1
          end
          [codes, lengths]
        end

        def category(value)
          magnitude = value.abs
          result = 0
          while magnitude.positive?
            result += 1
            magnitude >>= 1
          end
          result
        end

        def encode_block(bits, dc_difference, coefficients)
          dc_category = category(dc_difference)
          bits.write(DC_CODE[dc_category], DC_LENGTH[dc_category])
          bits.write_magnitude(dc_difference, dc_category)
          zero_run = 0
          (1...64).each do |zigzag_index|
            value = coefficients[ZIGZAG[zigzag_index]]
            if value.zero?
              zero_run += 1
              next
            end
            while zero_run >= 16
              bits.write(AC_CODE[0xF0], AC_LENGTH[0xF0])
              zero_run -= 16
            end
            value_category = category(value)
            symbol = (zero_run << 4) | value_category
            bits.write(AC_CODE[symbol], AC_LENGTH[symbol])
            bits.write_magnitude(value, value_category)
            zero_run = 0
          end
          bits.write(AC_CODE[0x00], AC_LENGTH[0x00]) if zero_run.positive?
        end

        def write_marker(out, marker)
          out << 0xFF
          out << marker
        end

        def write_app0(out)
          write_marker(out, 0xE0)
          out << 0
          out << 16
          out << "JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00".b
        end

        def write_dqt(out)
          write_marker(out, 0xDB)
          out << 0
          out << 67
          out << 0
          ZIGZAG.each { |index| out << QUANTIZATION[index] }
        end

        def write_sof0(out, width, height)
          write_marker(out, 0xC0)
          out << [0, 11, 8, (height >> 8) & 0xFF, height & 0xFF,
                  (width >> 8) & 0xFF, width & 0xFF, 1, 1, 0x11, 0].pack("C*")
        end

        def write_dht(out, table_info, bits, values)
          write_marker(out, 0xC4)
          length = 3 + 16 + values.length
          out << ((length >> 8) & 0xFF)
          out << (length & 0xFF)
          out << table_info
          bits.each { |count| out << count }
          values.each { |value| out << value }
        end

        def write_sos(out)
          write_marker(out, 0xDA)
          out << [0, 8, 1, 1, 0, 0, 63, 0].pack("C*")
        end
      end

      DC_CODE, DC_LENGTH = build_huffman(DC_BITS, DC_VALUES)
      AC_CODE, AC_LENGTH = build_huffman(AC_BITS, AC_VALUES)
    end

    def self.encode_jpeg(width, height, pixels)
      JpegEncoder.encode(width, height, pixels)
    end
  end
end
