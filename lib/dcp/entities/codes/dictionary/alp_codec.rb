# frozen_string_literal: true

module DCP
  class AlpCodec
    MAXIMUM_DECIMAL_EXPONENT = 18
    LONG_MIN = -(1 << 63)
    LONG_MAX = (1 << 63) - 1
    MASK_32 = Constants::MASK_32
    MASK_64 = Constants::MASK_64

    class << self
      def write_doubles(output, values)
        if output.nil? || values.nil?
          raise InvalidArgumentError, "Output and values must not be null."
        end

        double_values = values.map(&:to_f)
        exponent = choose_exponent_doubles(double_values)
        scale = 10.0**exponent
        BitStreamCodecSupport.write_unsigned(
          output, double_values.length, Constants::BITS_IN_AN_INT
        )
        BitStreamCodecSupport.write_unsigned(
          output, exponent, Constants::BITS_IN_A_BYTE
        )
        double_values.each do |value|
          fits = fits_double?(value, scale)
          output.write_bit(fits ? Bit::TRUE : Bit::FALSE)
          if fits
            rounded = java_round(value * scale)
            BitStreamCodecSupport.write_fixed_width(
              output, ZigZagUtil.zigzag_encode(rounded), Constants::BITS_IN_A_LONG
            )
          else
            BitStreamCodecSupport.write_fixed_width(
              output, double_bits(value), Constants::BITS_IN_A_LONG
            )
          end
        end
        nil
      end

      def read_doubles(input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        count = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        raise InvalidArgumentError, "Invalid ALP count." if count.negative?

        exponent = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        if exponent > MAXIMUM_DECIMAL_EXPONENT
          raise InvalidArgumentError, "ALP exponent out of range: #{exponent}"
        end

        scale = 10.0**exponent
        Array.new(count) do
          if input.read_bit.true?
            scaled = ZigZagUtil.zigzag_decode(
              BitStreamCodecSupport.read_fixed_width(input, Constants::BITS_IN_A_LONG)
            )
            scaled.to_f / scale
          else
            bits = BitStreamCodecSupport.read_fixed_width(
              input, Constants::BITS_IN_A_LONG
            ) & MASK_64
            [bits].pack("Q>").unpack1("G")
          end
        end
      end

      def write_floats(output, values)
        if output.nil? || values.nil?
          raise InvalidArgumentError, "Output and values must not be null."
        end

        float_values = values.map { |value| float32_to_float(value.to_f) }
        exponent = choose_exponent_floats(float_values)
        scale = 10.0**exponent
        BitStreamCodecSupport.write_unsigned(
          output, float_values.length, Constants::BITS_IN_AN_INT
        )
        BitStreamCodecSupport.write_unsigned(
          output, exponent, Constants::BITS_IN_A_BYTE
        )
        float_values.each do |value|
          fits = fits_float?(value, scale)
          output.write_bit(fits ? Bit::TRUE : Bit::FALSE)
          if fits
            rounded = java_round(value * scale)
            BitStreamCodecSupport.write_fixed_width(
              output, ZigZagUtil.zigzag_encode(rounded), Constants::BITS_IN_A_LONG
            )
          else
            BitStreamCodecSupport.write_fixed_width(
              output, float32_bits(value), Constants::BITS_IN_AN_INT
            )
          end
        end
        nil
      end

      def read_floats(input)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        count = signed_int32(
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
        )
        raise InvalidArgumentError, "Invalid ALP count." if count.negative?

        exponent = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        if exponent > MAXIMUM_DECIMAL_EXPONENT
          raise InvalidArgumentError, "ALP exponent out of range: #{exponent}"
        end

        scale = 10.0**exponent
        Array.new(count) do
          if input.read_bit.true?
            scaled = ZigZagUtil.zigzag_decode(
              BitStreamCodecSupport.read_fixed_width(input, Constants::BITS_IN_A_LONG)
            )
            float32_to_float(scaled.to_f / scale)
          else
            bits = BitStreamCodecSupport.read_fixed_width(
              input, Constants::BITS_IN_AN_INT
            ) & MASK_32
            [bits].pack("N").unpack1("g")
          end
        end
      end

      private

      def choose_exponent_doubles(values)
        best_exponent = 0
        best_fits = -1
        0.upto(MAXIMUM_DECIMAL_EXPONENT) do |exponent|
          scale = 10.0**exponent
          fits = values.count { |value| fits_double?(value, scale) }
          if fits > best_fits
            best_fits = fits
            best_exponent = exponent
          end
        end
        best_exponent
      end

      def choose_exponent_floats(values)
        best_exponent = 0
        best_fits = -1
        0.upto(MAXIMUM_DECIMAL_EXPONENT) do |exponent|
          scale = 10.0**exponent
          fits = values.count { |value| fits_float?(value, scale) }
          if fits > best_fits
            best_fits = fits
            best_exponent = exponent
          end
        end
        best_exponent
      end

      def fits_double?(value, scale)
        return false unless value.finite?

        scaled = value * scale
        return false unless scaled.finite?
        return false if scaled.abs >= 9.0e18

        rounded = java_round(scaled)
        return false if rounded == LONG_MAX || rounded == LONG_MIN

        double_bits(rounded.to_f / scale) == double_bits(value)
      end

      def fits_float?(value, scale)
        return false unless value.finite?

        scaled = value * scale
        return false unless scaled.finite?
        return false if scaled.abs >= 9.0e18

        rounded = java_round(scaled)
        return false if rounded == LONG_MAX || rounded == LONG_MIN

        reconstructed = float32_to_float(rounded.to_f / scale)
        float32_bits(reconstructed) == float32_bits(value)
      end

      def java_round(value)
        return 0 if value.nan?
        return LONG_MAX if value == Float::INFINITY
        return LONG_MIN if value == -Float::INFINITY

        floor_value = value.floor
        rounded = (value - floor_value) >= 0.5 ? floor_value + 1 : floor_value
        return LONG_MAX if rounded >= LONG_MAX
        return LONG_MIN if rounded <= LONG_MIN

        rounded
      end

      def float32_to_float(value)
        [value].pack("g").unpack1("g")
      end

      def float32_bits(value)
        [value].pack("g").unpack1("N")
      end

      def double_bits(value)
        [value].pack("G").unpack1("Q>")
      end

      def signed_int32(value)
        masked = value & MASK_32
        masked >= (1 << 31) ? masked - (1 << 32) : masked
      end
    end
  end
end
