# frozen_string_literal: true

require "dcp"
require_relative "support"

module DCP
  module Examples
    class Jpeg2000Encoder
      MAGIC = "DCPJ2K\x01".b.freeze

      class << self
        def encode(width, height, pixels, levels, quantization_step)
          validate_encode_args(width, height, pixels, levels, quantization_step)
          padded_width = pad(width, levels)
          padded_height = pad(height, levels)
          coefficients = Array.new(padded_width * padded_height, 0.0)
          padded_height.times do |y|
            padded_width.times do |x|
              coefficients[(y * padded_width) + x] =
                (pixels[[height - 1, y].min * width + [width - 1, x].min] & 0xFF).to_f
            end
          end
          forward_levels(coefficients, padded_width, padded_height, levels)
          quantized = ScalarQuantizer.quantize(coefficients, quantization_step)
          varints = to_varints(quantized)
          compressed = encode_stream(RangeCodec.new, varints, varints.bytesize)

          output = ByteArrayBitOutputStream.new
          output.write_bytes(MAGIC)
          UnsignedInteger.new(width, 16).write_to(output)
          UnsignedInteger.new(height, 16).write_to(output)
          UnsignedInteger.new(levels, 8).write_to(output)
          Decimal.new(quantization_step).write_to(output)
          UnsignedInteger.new(varints.bytesize, 32).write_to(output)
          UnsignedInteger.new(compressed.bytesize, 32).write_to(output)
          output.write_bytes(compressed)
          output.to_bytes
        end

        def decode(encoded)
          raise InvalidArgumentError, "Invalid JPEG 2000 example stream." unless encoded.is_a?(String) && encoded.bytesize >= MAGIC.bytesize

          input = ByteArrayBitInputStream.new(encoded)
          begin
            magic = input.read_bytes(MAGIC.bytesize)
            raise InvalidArgumentError, "Invalid JPEG 2000 example stream." unless magic == MAGIC

            width = UnsignedInteger.read_from(input, 16).value
            height = UnsignedInteger.read_from(input, 16).value
            levels = UnsignedInteger.read_from(input, 8).value
            step = Decimal.read_from(input).double_value
            varint_length = read_payload_length(input)
            compressed_length = read_payload_length(input)
            if width < 1 || height < 1 || levels < 1 || levels > 4 || !step.finite? || step <= 0.0
              raise InvalidArgumentError, "Invalid JPEG 2000 example header."
            end
            if compressed_length > input.available
              raise InvalidArgumentError, "Invalid JPEG 2000 example header."
            end
            compressed = input.read_bytes(compressed_length)
            varints = decode_stream(RangeCodec.new, compressed, varint_length)
            padded_width = pad(width, levels)
            padded_height = pad(height, levels)
            quantized = from_varints(varints, padded_width * padded_height)
            coefficients = ScalarQuantizer.dequantize(quantized, step)
            inverse_levels(coefficients, padded_width, padded_height, levels)
            pixels = Array.new(width * height)
            height.times do |y|
              width.times do |x|
                pixels[(y * width) + x] = clamp_pixel(coefficients[(y * padded_width) + x])
              end
            end
            pixels
          rescue InvalidStateError
            raise InvalidArgumentError, "Invalid JPEG 2000 example stream."
          end
        end

        private

        def validate_encode_args(width, height, pixels, levels, quantization_step)
          unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive?
            raise InvalidArgumentError, "Invalid grayscale image dimensions."
          end
          unless pixels.is_a?(Array) && pixels.length == width * height
            raise InvalidArgumentError, "Invalid grayscale image dimensions."
          end
          unless pixels.all? { |pixel| pixel.is_a?(Integer) }
            raise InvalidArgumentError, "Invalid grayscale pixel value."
          end
          unless levels.is_a?(Integer) && levels.between?(1, 4)
            raise InvalidArgumentError, "Wavelet levels must be in range 1-4."
          end
          unless quantization_step.is_a?(Numeric) && quantization_step.to_f.finite? && quantization_step.to_f.positive?
            raise InvalidArgumentError, "Quantization step must be positive and finite."
          end
        end

        def pad(size, levels)
          multiple = 1 << levels
          ((size + multiple - 1) / multiple) * multiple
        end

        def forward_levels(data, width, height, levels)
          return if levels.zero?

          forward_2d(data, width, height)
          half_width = width / 2
          half_height = height / 2
          approximation = Array.new(half_width * half_height, 0.0)
          half_height.times do |y|
            half_width.times do |x|
              approximation[(y * half_width) + x] = data[(y * width) + x]
            end
          end
          forward_levels(approximation, half_width, half_height, levels - 1)
          half_height.times do |y|
            half_width.times do |x|
              data[(y * width) + x] = approximation[(y * half_width) + x]
            end
          end
        end

        def inverse_levels(data, width, height, levels)
          return if levels.zero?

          half_width = width / 2
          half_height = height / 2
          approximation = Array.new(half_width * half_height, 0.0)
          half_height.times do |y|
            half_width.times do |x|
              approximation[(y * half_width) + x] = data[(y * width) + x]
            end
          end
          inverse_levels(approximation, half_width, half_height, levels - 1)
          half_height.times do |y|
            half_width.times do |x|
              data[(y * width) + x] = approximation[(y * half_width) + x]
            end
          end
          inverse_2d(data, width, height)
        end

        def forward_2d(data, width, height)
          height.times do |y|
            row = data[y * width, width]
            transformed = DiscreteWaveletTransform.lift97_forward(row)
            width.times { |x| data[(y * width) + x] = transformed[x] }
          end
          width.times do |x|
            column = Array.new(height) { |y| data[(y * width) + x] }
            transformed = DiscreteWaveletTransform.lift97_forward(column)
            height.times { |y| data[(y * width) + x] = transformed[y] }
          end
        end

        def inverse_2d(data, width, height)
          width.times do |x|
            column = Array.new(height) { |y| data[(y * width) + x] }
            inverse = DiscreteWaveletTransform.lift97_inverse(column)
            height.times { |y| data[(y * width) + x] = inverse[y] }
          end
          height.times do |y|
            row = data[y * width, width]
            inverse = DiscreteWaveletTransform.lift97_inverse(row)
            width.times { |x| data[(y * width) + x] = inverse[x] }
          end
        end

        def read_payload_length(input)
          value = UnsignedInteger.read_from(input, 32).value
          raise InvalidArgumentError, "Invalid JPEG 2000 example header." if value > 0x7FFFFFFF

          value
        end

        def clamp_pixel(value)
          return 0 unless value.finite?

          rounded = (value + 0.5).floor
          return 0 if rounded.negative?
          return 255 if rounded > 255

          rounded
        end

        def encode_stream(codec, input, hint)
          output = ByteArrayBitOutputStream.new
          codec.encode_to(output, ByteArrayBitInputStream.new(input), hint)
          output.to_bytes
        end

        def decode_stream(codec, encoded, hint)
          output = ByteArrayBitOutputStream.new
          codec.decode_from(ByteArrayBitInputStream.new(encoded), output, hint)
          output.to_bytes
        end

        def to_varints(values)
          raise InvalidArgumentError, "Values must not be null." if values.nil?

          output = ByteArrayBitOutputStream.new
          values.each do |value|
            unless value.is_a?(Integer) && value.between?(-(1 << 31), (1 << 31) - 1)
              raise InvalidArgumentError, "Varint value must be an integer: #{value.inspect}"
            end
            Base128Varint.write_signed(output, value)
          end
          output.to_bytes
        end

        def from_varints(data, count)
          raise InvalidArgumentError, "Data must not be null." if data.nil?
          raise InvalidArgumentError, "Count must be non-negative." unless count.is_a?(Integer) && count >= 0

          input = ByteArrayBitInputStream.new(data)
          Array.new(count) { read_int_varint(input) }
        end

        def read_int_varint(input)
          before_bytes = input.metrics.bytes_read
          decoded = Base128Varint.read_signed(input)
          raise InvalidArgumentError, "Varint too long." if input.metrics.bytes_read - before_bytes > 5
          unless decoded.between?(-(1 << 31), (1 << 31) - 1)
            raise InvalidArgumentError, "Varint value is out of int range."
          end

          decoded
        rescue InvalidStateError
          raise InvalidArgumentError, "Truncated varint stream."
        end
      end
    end

    def self.encode_jpeg2000(width, height, pixels, levels, quantization_step)
      Jpeg2000Encoder.encode(width, height, pixels, levels, quantization_step)
    end

    def self.decode_jpeg2000(encoded)
      Jpeg2000Encoder.decode(encoded)
    end
  end
end
