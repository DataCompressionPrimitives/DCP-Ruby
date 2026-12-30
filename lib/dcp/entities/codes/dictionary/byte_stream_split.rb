# frozen_string_literal: true

module DCP
  class ByteStreamSplit
    MASK_32 = Constants::MASK_32

    class << self
      def write_floats(output, values)
        if output.nil? || values.nil?
          raise InvalidArgumentError, "Output and values must not be null."
        end

        BitStreamCodecSupport.write_unsigned(output, values.length, Constants::BITS_IN_AN_INT)
        bits_values = values.map { |value| [value.to_f].pack("g").unpack1("N") }
        Constants::BYTES_IN_AN_INT.times do |lane|
          shift = lane * Constants::BITS_IN_A_BYTE
          bits_values.each { |bits| output.write_byte((bits >> shift) & 0xFF) }
        end
        nil
      end

      def read_floats(input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        count = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        raise InvalidArgumentError, "Invalid byte-stream-split count." if count.negative?

        bits_values = Array.new(count, 0)
        Constants::BYTES_IN_AN_INT.times do |lane|
          shift = lane * Constants::BITS_IN_A_BYTE
          count.times do |index|
            bits_values[index] |= (input.read_byte & 0xFF) << shift
          end
        end
        bits_values.map { |bits| [bits].pack("N").unpack1("g") }
      end

      def write_doubles(output, values)
        if output.nil? || values.nil?
          raise InvalidArgumentError, "Output and values must not be null."
        end

        BitStreamCodecSupport.write_unsigned(output, values.length, Constants::BITS_IN_AN_INT)
        bits_values = values.map { |value| [value.to_f].pack("G").unpack1("Q>") }
        Constants::BYTES_IN_A_LONG.times do |lane|
          shift = lane * Constants::BITS_IN_A_BYTE
          bits_values.each { |bits| output.write_byte((bits >> shift) & 0xFF) }
        end
        nil
      end

      def read_doubles(input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        count = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        raise InvalidArgumentError, "Invalid byte-stream-split count." if count.negative?

        bits_values = Array.new(count, 0)
        Constants::BYTES_IN_A_LONG.times do |lane|
          shift = lane * Constants::BITS_IN_A_BYTE
          count.times do |index|
            bits_values[index] |= (input.read_byte & 0xFF) << shift
          end
        end
        bits_values.map { |bits| [bits].pack("Q>").unpack1("G") }
      end

      private

      def signed_int32(value)
        masked = value & MASK_32
        masked >= (1 << 31) ? masked - (1 << 32) : masked
      end
    end
  end
end
