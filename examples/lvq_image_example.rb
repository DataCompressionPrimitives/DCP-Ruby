# frozen_string_literal: true

require "dcp"
require_relative "support"

module DCP
  module Examples
    LvqImageSummary = Struct.new(:width, :height, :encoded_bytes, :raw_bytes, :psnr, keyword_init: true)

    class LvqImageExample
      LEARNING_RATE = 0.15

      class << self
        def sample_image(width, height)
          unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive?
            raise InvalidArgumentError, "Invalid grayscale image dimensions."
          end
          pixels = Array.new(width * height)
          height.times do |y|
            width.times do |x|
              dx = x - (width / 2)
              dy = y - (height / 2)
              ring = ((dx * dx) + (dy * dy) - 100).abs < 40 ? 90 : 0
              value = 30 + ((x * 120) / width) + ((y * 80) / height) + ring
              pixels[(y * width) + x] = [[0, value].max, 255].min
            end
          end
          pixels
        end

        def encode(width, height, pixels, block_size, code_count, passes)
          validate_encode_args(width, height, pixels, block_size, code_count, passes)
          blocks_w = width / block_size
          blocks_h = height / block_size
          block_count = blocks_h * blocks_w
          dimension = block_size * block_size
          actual_codes = [code_count, block_count].min
          raise InvalidArgumentError, "Invalid LVQ parameters." if actual_codes > 255

          blocks = Array.new(block_count) { Array.new(dimension, 0.0) }
          blocks_h.times do |by|
            blocks_w.times do |bx|
              block_index = (by * blocks_w) + bx
              block_size.times do |y|
                block_size.times do |x|
                  blocks[block_index][(y * block_size) + x] =
                    pixels[((by * block_size) + y) * width + (bx * block_size) + x].to_f
                end
              end
            end
          end

          codebook = Array.new(actual_codes) do |code|
            sample = (code * block_count) / actual_codes
            blocks[sample].dup
          end
          passes.times do
            blocks.each do |block|
              weights = codebook[nearest_code(block, codebook)]
              dimension.times do |dim|
                difference = block[dim] - weights[dim]
                weights[dim] += LEARNING_RATE * difference / (1.0 + (0.5 * difference.abs / 255.0))
              end
            end
          end

          bits_per_index = bits_per_index(actual_codes)
          output = ByteArrayBitOutputStream.new
          UnsignedInteger.new(width, 16).write_to(output)
          UnsignedInteger.new(height, 16).write_to(output)
          UnsignedInteger.new(block_size, 8).write_to(output)
          UnsignedInteger.new(actual_codes, 8).write_to(output)
          codebook.each do |vector|
            vector.each { |value| UnsignedInteger.new(clamp(value), 8).write_to(output) }
          end
          blocks.each do |block|
            UnsignedInteger.new(nearest_code(block, codebook), bits_per_index).write_to(output)
          end
          output.to_bytes
        end

        def decode(encoded)
          raise InvalidArgumentError, "Invalid LVQ header." unless encoded.is_a?(String)

          input = ByteArrayBitInputStream.new(encoded)
          begin
            width = UnsignedInteger.read_from(input, 16).value
            height = UnsignedInteger.read_from(input, 16).value
            block_size = UnsignedInteger.read_from(input, 8).value
            code_count = UnsignedInteger.read_from(input, 8).value
          rescue InvalidStateError
            raise InvalidArgumentError, "Invalid LVQ header."
          end
          if code_count < 1 || block_size < 1 || width <= 0 || height <= 0 ||
             (width % block_size) != 0 || (height % block_size) != 0
            raise InvalidArgumentError, "Invalid LVQ header."
          end

          dimension = block_size * block_size
          raise InvalidArgumentError, "Truncated LVQ stream." if encoded.bytesize < 6 + (code_count * dimension)

          codebook = begin
            Array.new(code_count) do
              Array.new(dimension) { UnsignedInteger.read_from(input, 8).value.to_f }
            end
          rescue InvalidStateError
            raise InvalidArgumentError, "Truncated LVQ stream."
          end

          bits_per_index = bits_per_index(code_count)
          blocks_w = width / block_size
          blocks_h = height / block_size
          pixels = Array.new(width * height, 0)
          begin
            blocks_h.times do |by|
              blocks_w.times do |bx|
                code = UnsignedInteger.read_from(input, bits_per_index).value
                raise InvalidArgumentError, "LVQ index out of range." if code >= code_count

                vector = codebook[code]
                block_size.times do |y|
                  block_size.times do |x|
                    pixels[((by * block_size) + y) * width + (bx * block_size) + x] =
                      (vector[(y * block_size) + x] + 0.5).floor
                  end
                end
              end
            end
          rescue InvalidStateError
            raise InvalidArgumentError, "Truncated LVQ stream."
          end
          pixels
        end

        def psnr(original, reconstructed)
          raise InvalidArgumentError, "Image arrays must not be null." if original.nil? || reconstructed.nil?
          unless original.respond_to?(:length) && reconstructed.respond_to?(:length) &&
                 original.length == reconstructed.length
            raise InvalidArgumentError, "Image sizes must match."
          end
          return Float::NAN if original.empty?

          error = 0.0
          original.each_with_index do |value, index|
            difference = (value - reconstructed[index]).to_f
            error += difference * difference
          end
          mean_squared_error = error / original.length
          return Float::INFINITY if mean_squared_error.zero?

          10.0 * Math.log10((255.0 * 255.0) / mean_squared_error)
        end

        def run
          width = 64
          height = 48
          pixels = sample_image(width, height)
          encoded = encode(width, height, pixels, 4, 32, 4)
          decoded = decode(encoded)
          LvqImageSummary.new(
            width: width,
            height: height,
            encoded_bytes: encoded.bytesize,
            raw_bytes: pixels.length,
            psnr: psnr(pixels, decoded)
          )
        end

        private

        def validate_encode_args(width, height, pixels, block_size, code_count, passes)
          unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive? &&
                 width <= 0xFFFF && height <= 0xFFFF
            raise InvalidArgumentError, "Invalid grayscale image dimensions."
          end
          unless block_size.is_a?(Integer) && block_size.positive? && block_size <= 255 &&
                 (width % block_size).zero? && (height % block_size).zero?
            raise InvalidArgumentError, "Image dimensions must be multiples of block size."
          end
          unless pixels.is_a?(Array) && pixels.length == width * height
            raise InvalidArgumentError, "Invalid LVQ image pixels."
          end
          unless pixels.all? { |pixel| pixel.is_a?(Integer) }
            raise InvalidArgumentError, "Invalid LVQ image pixels."
          end
          unless code_count.is_a?(Integer) && code_count.between?(1, 256)
            raise InvalidArgumentError, "Invalid LVQ parameters."
          end
          unless passes.is_a?(Integer) && passes >= 0
            raise InvalidArgumentError, "Invalid LVQ parameters."
          end
        end

        def distance(first, second)
          total = 0.0
          first.length.times do |index|
            difference = first[index] - second[index]
            total += difference * difference
          end
          Math.sqrt(total)
        end

        def nearest_code(block, codebook)
          winner = 0
          best_distance = distance(block, codebook[0])
          codebook.length.times do |code|
            next if code.zero?

            candidate = distance(block, codebook[code])
            next unless candidate < best_distance

            best_distance = candidate
            winner = code
          end
          winner
        end

        def bits_per_index(code_count)
          code_count <= 1 ? 1 : (code_count - 1).bit_length
        end

        def clamp(value)
          rounded = (value + 0.5).floor
          return 0 if rounded.negative?
          return 255 if rounded > 255

          rounded
        end
      end
    end

    def self.encode_lvq_image(width, height, pixels, block_size, code_count, passes)
      LvqImageExample.encode(width, height, pixels, block_size, code_count, passes)
    end

    def self.decode_lvq_image(encoded)
      LvqImageExample.decode(encoded)
    end
  end
end
