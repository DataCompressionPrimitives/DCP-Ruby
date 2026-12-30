# frozen_string_literal: true

require "dcp"

module DCP
  module Examples
    module VideoSupport
      MAXIMUM_INT_VARINT_BYTES = 5
      INT_MIN = -(1 << 31)
      INT_MAX = (1 << 31) - 1
      DEFAULT_HINT = Object.new.freeze

      module_function

      def encode_stream(codec, input, hint = DEFAULT_HINT)
        raise InvalidArgumentError, "Codec must not be null." if codec.nil?
        unless codec.respond_to?(:encode_to)
          raise InvalidArgumentError, "Codec must respond to encode_to."
        end
        raise InvalidArgumentError, "Input must not be null." if input.nil?
        raise InvalidArgumentError, "Input must be a String." unless input.is_a?(String)

        hint = input.bytesize if hint.equal?(DEFAULT_HINT)
        output = ByteArrayBitOutputStream.new
        codec.encode_to(output, ByteArrayBitInputStream.new(input.b), hint)
        output.to_bytes
      end

      def decode_stream(codec, encoded, length)
        raise InvalidArgumentError, "Codec must not be null." if codec.nil?
        unless codec.respond_to?(:decode_from)
          raise InvalidArgumentError, "Codec must respond to decode_from."
        end
        raise InvalidArgumentError, "Encoded data must not be null." if encoded.nil?
        raise InvalidArgumentError, "Encoded data must be a String." unless encoded.is_a?(String)
        unless length.is_a?(Integer) && length >= 0
          raise InvalidArgumentError, "Length hint must be a non-negative integer."
        end

        output = ByteArrayBitOutputStream.new
        codec.decode_from(ByteArrayBitInputStream.new(encoded.b), output, length)
        output.to_bytes
      end

      def write_varint(output, value)
        raise InvalidArgumentError, "Output must be a String." unless output.is_a?(String)
        validate_int32(value)

        encoded_output = ByteArrayBitOutputStream.new
        Base128Varint.write_signed(encoded_output, value)
        output << encoded_output.to_bytes
      end

      def read_varint(data, position = 0)
        raise InvalidArgumentError, "Data must not be null." if data.nil?
        raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)
        if !position.is_a?(Integer) || position.negative? || position >= data.bytesize
          raise InvalidArgumentError, "Truncated varint stream."
        end

        input = ByteArrayBitInputStream.new(data, position, data.bytesize - position)
        before_bytes = input.metrics.bytes_read
        decoded = begin
          Base128Varint.read_signed(input)
        rescue InvalidStateError
          raise InvalidArgumentError, "Truncated varint stream."
        end
        if input.metrics.bytes_read - before_bytes > MAXIMUM_INT_VARINT_BYTES
          raise InvalidArgumentError, "Varint too long."
        end
        if decoded < INT_MIN || decoded > INT_MAX
          raise InvalidArgumentError, "Varint value is out of int range."
        end

        [decoded, position + (input.metrics.bytes_read - before_bytes)]
      end

      def psnr(original, reconstructed)
        raise InvalidArgumentError, "Image arrays must not be null." if original.nil? || reconstructed.nil?
        unless original.is_a?(Array) && reconstructed.is_a?(Array)
          raise InvalidArgumentError, "Image arrays must be Arrays."
        end
        raise InvalidArgumentError, "Image sizes must match." unless original.length == reconstructed.length
        return Float::NAN if original.empty?

        error = 0.0
        original.each_index do |index|
          difference = original[index].to_f - reconstructed[index].to_f
          error += difference * difference
        end
        mean_squared_error = error / original.length
        return Float::INFINITY if mean_squared_error.zero?

        10.0 * Math.log10((255.0 * 255.0) / mean_squared_error)
      end

      def sample_grayscale(width, height)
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

      def sample_crop(source, source_width, source_height, target_width, target_height, offset_x, offset_y)
        raise InvalidArgumentError, "Source pixels must be an Array." unless source.is_a?(Array)
        unless source_width.is_a?(Integer) && source_height.is_a?(Integer) &&
               source_width.positive? && source_height.positive?
          raise InvalidArgumentError, "Invalid source image dimensions."
        end
        if source.length < source_width * source_height
          raise InvalidArgumentError, "Source pixels are shorter than source dimensions."
        end
        unless target_width.is_a?(Integer) && target_height.is_a?(Integer) &&
               target_width.positive? && target_height.positive?
          raise InvalidArgumentError, "Invalid target image dimensions."
        end
        unless offset_x.is_a?(Integer) && offset_y.is_a?(Integer)
          raise InvalidArgumentError, "Crop offsets must be integers."
        end

        result = Array.new(target_width * target_height)
        target_height.times do |y|
          sy = [[0, offset_y + y].max, source_height - 1].min
          target_width.times do |x|
            sx = [[0, offset_x + x].max, source_width - 1].min
            result[(y * target_width) + x] = source[(sy * source_width) + sx]
          end
        end
        result
      end

      def trunc_div(numerator, denominator)
        if numerator >= 0
          numerator / denominator
        else
          -((-numerator) / denominator)
        end
      end

      def trunc_mod(value, divisor)
        value - (trunc_div(value, divisor) * divisor)
      end

      def validate_int32(value)
        unless value.is_a?(Integer) && value >= INT_MIN && value <= INT_MAX
          raise InvalidArgumentError, "Varint value is out of int range."
        end
      end
      private_class_method :validate_int32
    end
  end
end
