# frozen_string_literal: true

require "dcp"

module DCP
  module Examples
    module ExampleStreams
      MAXIMUM_INT_VARINT_BYTES = 5
      INT32_MIN = -(1 << 31)
      INT32_MAX = (1 << 31) - 1

      module_function

      def encode(codec, input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?
        raise InvalidArgumentError, "Input must be a String." unless input.is_a?(String)

        encode_with_hint(codec, input.bytesize, input)
      end

      def encode_with_hint(codec, hint, input)
        raise InvalidArgumentError, "Codec must not be null." if codec.nil?
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        output = ByteArrayBitOutputStream.new
        codec.encode_to(output, ByteArrayBitInputStream.new(input), hint)
        output.to_bytes
      end

      def decode(codec, encoded, length)
        raise InvalidArgumentError, "Encoded data must not be null." if encoded.nil?

        decode_with_hint(codec, length, encoded)
      end

      def decode_with_hint(codec, hint, encoded)
        raise InvalidArgumentError, "Codec must not be null." if codec.nil?
        raise InvalidArgumentError, "Encoded data must not be null." if encoded.nil?

        output = ByteArrayBitOutputStream.new
        codec.decode_from(ByteArrayBitInputStream.new(encoded), output, hint)
        output.to_bytes
      end

      def to_varints(values)
        raise InvalidArgumentError, "Values must not be null." if values.nil?

        output = ByteArrayBitOutputStream.new
        values.each do |value|
          validate_int32(value)
          Base128Varint.write_signed(output, value)
        end
        output.to_bytes
      end

      def from_varints(data, count)
        raise InvalidArgumentError, "Data must not be null." if data.nil?
        raise InvalidArgumentError, "Count must be non-negative." if count.negative?

        input_stream = ByteArrayBitInputStream.new(data)
        Array.new(count) { read_int_varint(input_stream) }
      end

      def write_varint(output, value)
        raise InvalidArgumentError, "Output must not be null." if output.nil?

        validate_int32(value)
        encoded_output = ByteArrayBitOutputStream.new
        Base128Varint.write_signed(encoded_output, value)
        encoded = encoded_output.to_bytes
        if output.is_a?(String)
          output << encoded
        elsif output.respond_to?(:write_bytes)
          output.write_bytes(encoded)
        else
          raise InvalidArgumentError, "Output must accept bytes."
        end
        nil
      end

      def read_varint(data, position = 0)
        raise InvalidArgumentError, "Data must not be null." if data.nil?
        if position.negative? || position >= data.bytesize
          raise InvalidArgumentError, "Truncated varint stream."
        end

        input_stream = ByteArrayBitInputStream.new(data, position, data.bytesize - position)
        value = read_int_varint(input_stream)
        [value, position + input_stream.metrics.bytes_read]
      end

      def validate_int32(value)
        unless value.is_a?(Integer)
          raise InvalidArgumentError, "Varint value must be an integer: #{value.inspect}"
        end
        if value < INT32_MIN || value > INT32_MAX
          raise InvalidArgumentError, "Varint value is out of int range."
        end

        nil
      end
      private_class_method :validate_int32

      def read_int_varint(input_stream)
        before_bytes = input_stream.metrics.bytes_read
        decoded =
          begin
            Base128Varint.read_signed(input_stream)
          rescue InvalidStateError => error
            raise InvalidArgumentError, "Truncated varint stream.", cause: error
          end
        if input_stream.metrics.bytes_read - before_bytes > MAXIMUM_INT_VARINT_BYTES
          raise InvalidArgumentError, "Varint too long."
        end
        if decoded < INT32_MIN || decoded > INT32_MAX
          raise InvalidArgumentError, "Varint value is out of int range."
        end

        decoded
      end
      private_class_method :read_int_varint
    end
  end
end
