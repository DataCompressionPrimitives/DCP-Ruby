# frozen_string_literal: true

module DCP
  class DeltaCodec
    LONG_MIN = -(1 << 63)
    LONG_MAX = (1 << 63) - 1
    INT_MAX = (1 << 31) - 1

    class << self
      def encode(values)
        raise InvalidArgumentError, "Values must not be null." if values.nil?

        deltas = []
        previous_value = 0
        values.each do |value|
          delta = value - previous_value
          if delta < LONG_MIN || delta > LONG_MAX
            raise InvalidArgumentError, "Delta value out of range."
          end
          deltas << delta
          previous_value = value
        end
        deltas
      end

      def decode(deltas)
        raise InvalidArgumentError, "Deltas must not be null." if deltas.nil?

        values = []
        current_value = 0
        deltas.each do |delta|
          current_value += delta
          if current_value < LONG_MIN || current_value > LONG_MAX
            raise InvalidArgumentError, "Delta decoded value out of range."
          end
          values << current_value
        end
        values
      end

      def write_to(bit_output_stream, values, delta_bits)
        raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?
        raise InvalidArgumentError, "Values must not be null." if values.nil?
        validate_delta_bits(delta_bits)

        deltas = encode(values)
        BitStreamCodecSupport.write_unsigned(
          bit_output_stream, values.length, Constants::BITS_IN_AN_INT
        )
        deltas.each do |delta|
          BitStreamCodecSupport.write_signed(bit_output_stream, delta, delta_bits)
        end
        nil
      end

      def read_from(bit_input_stream, delta_bits)
        raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?
        validate_delta_bits(delta_bits)

        count = BitStreamCodecSupport.read_unsigned(
          bit_input_stream, Constants::BITS_IN_AN_INT
        )
        raise InvalidArgumentError, "Delta count out of range. Count: #{count}" if count > INT_MAX

        deltas = Array.new(count) do
          BitStreamCodecSupport.read_signed(bit_input_stream, delta_bits)
        end
        decode(deltas)
      end

      private

      def validate_delta_bits(delta_bits)
        return if delta_bits >= 1 && delta_bits <= Constants::BITS_IN_A_LONG

        raise InvalidArgumentError,
              "Delta width must be in range 1-64. Width: #{delta_bits}"
      end
    end
  end
end
