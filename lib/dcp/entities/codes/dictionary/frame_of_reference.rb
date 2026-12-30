# frozen_string_literal: true

module DCP
  class FrameOfReference
    MAXIMUM_LONG_RESIDUAL_BITS = Constants::BITS_IN_A_LONG - 1
    INT_MIN = -(1 << 31)
    INT_MAX = (1 << 31) - 1
    LONG_MIN = -(1 << 63)
    LONG_MAX = (1 << 63) - 1
    MASK_32 = Constants::MASK_32

    class << self
      def write_ints(output, values, block_size)
        if output.nil? || values.nil?
          raise InvalidArgumentError, "Output and values must not be null."
        end

        values.each do |value|
          if value < INT_MIN || value > INT_MAX
            raise InvalidArgumentError, "Integer value out of 32-bit range: #{value}"
          end
        end

        count = values.length
        BitStreamCodecSupport.write_unsigned(output, count, Constants::BITS_IN_AN_INT)
        BitStreamCodecSupport.write_unsigned(
          output, [0, block_size].max, Constants::BITS_IN_AN_INT
        )
        return if count.zero?

        actual_block_size = block_size <= 0 ? count : block_size
        start = 0
        while start < count
          length = [actual_block_size, count - start].min
          reference = values[start]
          maximum = reference
          index = 1
          while index < length
            value = values[start + index]
            reference = value if value < reference
            maximum = value if value > maximum
            index += 1
          end
          maximum_residual = maximum - reference
          width = maximum_residual.zero? ? 0 : maximum_residual.bit_length
          BitStreamCodecSupport.write_fixed_width(
            output, reference & MASK_32, Constants::BITS_IN_AN_INT
          )
          BitStreamCodecSupport.write_unsigned(
            output, width, Constants::BITS_IN_A_BYTE
          )
          length.times do |residual_index|
            residual = values[start + residual_index] - reference
            BitStreamCodecSupport.write_fixed_width(output, residual, width)
          end
          start += actual_block_size
        end
        nil
      end

      def read_ints(input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        count = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        block_size = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        if count.negative? || block_size.negative?
          raise InvalidArgumentError, "Invalid frame-of-reference header."
        end

        values = Array.new(count, 0)
        return values if count.zero?

        actual_block_size = block_size.zero? ? count : block_size
        start = 0
        while start < count
          length = [actual_block_size, count - start].min
          reference = signed_int32(
            BitStreamCodecSupport.read_fixed_width(input, Constants::BITS_IN_AN_INT)
          )
          width = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
          if width > Constants::BITS_IN_AN_INT
            raise InvalidArgumentError, "Invalid FOR bit width: #{width}"
          end

          length.times do |index|
            residual = BitStreamCodecSupport.read_fixed_width(input, width)
            values[start + index] = signed_int32(reference + residual)
          end
          start += actual_block_size
        end
        values
      end

      def write_longs(output, values, block_size)
        if output.nil? || values.nil?
          raise InvalidArgumentError, "Output and values must not be null."
        end

        values.each do |value|
          if value < LONG_MIN || value > LONG_MAX
            raise InvalidArgumentError, "Long value out of 64-bit range: #{value}"
          end
        end

        count = values.length
        BitStreamCodecSupport.write_unsigned(output, count, Constants::BITS_IN_AN_INT)
        BitStreamCodecSupport.write_unsigned(
          output, [0, block_size].max, Constants::BITS_IN_AN_INT
        )
        return if count.zero?

        actual_block_size = block_size <= 0 ? count : block_size
        start = 0
        while start < count
          length = [actual_block_size, count - start].min
          reference = values[start]
          maximum = reference
          index = 1
          while index < length
            value = values[start + index]
            reference = value if value < reference
            maximum = value if value > maximum
            index += 1
          end
          maximum_residual = maximum - reference
          if maximum_residual > LONG_MAX
            raise InvalidArgumentError,
                  "FOR residual exceeds #{MAXIMUM_LONG_RESIDUAL_BITS} bits."
          end
          width = maximum_residual.zero? ? 0 : maximum_residual.bit_length
          if width > MAXIMUM_LONG_RESIDUAL_BITS
            raise InvalidArgumentError,
                  "FOR residual exceeds #{MAXIMUM_LONG_RESIDUAL_BITS} bits."
          end
          BitStreamCodecSupport.write_fixed_width(
            output, reference, Constants::BITS_IN_A_LONG
          )
          BitStreamCodecSupport.write_unsigned(
            output, width, Constants::BITS_IN_A_BYTE
          )
          length.times do |residual_index|
            residual = values[start + residual_index] - reference
            if residual < LONG_MIN || residual > LONG_MAX
              raise InvalidArgumentError,
                    "FOR residual exceeds #{MAXIMUM_LONG_RESIDUAL_BITS} bits."
            end
            BitStreamCodecSupport.write_fixed_width(output, residual, width)
          end
          start += actual_block_size
        end
        nil
      end

      def read_longs(input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        count = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        block_size = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        if count.negative? || block_size.negative?
          raise InvalidArgumentError, "Invalid frame-of-reference header."
        end

        values = Array.new(count, 0)
        return values if count.zero?

        actual_block_size = block_size.zero? ? count : block_size
        start = 0
        while start < count
          length = [actual_block_size, count - start].min
          reference = BitStreamCodecSupport.read_fixed_width(
            input, Constants::BITS_IN_A_LONG
          )
          width = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
          if width > MAXIMUM_LONG_RESIDUAL_BITS
            raise InvalidArgumentError, "Invalid FOR bit width: #{width}"
          end

          length.times do |index|
            residual = BitStreamCodecSupport.read_fixed_width(input, width)
            values[start + index] = BitUtil.to_signed_64(reference + residual)
          end
          start += actual_block_size
        end
        values
      end

      private

      def signed_int32(value)
        masked = value & MASK_32
        masked >= (1 << 31) ? masked - (1 << 32) : masked
      end
    end
  end
end
