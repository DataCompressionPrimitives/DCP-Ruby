# frozen_string_literal: true

require_relative "../../errors"
require_relative "../../util/bit_util"
require_relative "../bit"

module DCP
  # Shared 32-bit arithmetic coding engine for multi-symbol and binary codecs.
  class ArithmeticCodingEngine
    MASK = (1 << 32) - 1
    HALF = 1 << 31
    QUARTER = 1 << 30
    THREE_QUARTERS = QUARTER * 3

    module Support
      module_function

      def wrap64(value)
        BitUtil.to_signed_64(value)
      end

      def trunc_div(value, divisor)
        quotient = value.abs / divisor
        value >= 0 ? quotient : -quotient
      end

      def validate_total(total)
        raise InvalidArgumentError, "Total must be positive." unless total.is_a?(Integer) && total.positive?
      end

      def validate_interval(symbol_low, symbol_high, total)
        validate_total(total)
        return if symbol_low.is_a?(Integer) && symbol_high.is_a?(Integer) &&
                  symbol_low >= 0 && symbol_high <= total && symbol_low < symbol_high

        raise InvalidArgumentError,
              "Invalid symbol interval. Low: #{symbol_low} High: #{symbol_high} Total: #{total}"
      end
    end

    class Encoder
      def initialize(bit_output_stream)
        raise InvalidArgumentError, "Bit output stream must not be null." if bit_output_stream.nil?

        @bit_output_stream = bit_output_stream
        @low = 0
        @high = MASK
        @pending_bits = 0
      end

      def encode(symbol_low, symbol_high, total)
        Support.validate_interval(symbol_low, symbol_high, total)
        range = @high - @low + 1
        new_low = Support.wrap64(
          @low + Support.trunc_div(Support.wrap64(range * symbol_low), total)
        )
        new_high = Support.wrap64(
          @low + Support.trunc_div(Support.wrap64(range * symbol_high), total) - 1
        )
        @low = new_low
        @high = new_high

        loop do
          if @high < HALF
            output_bit(false)
            output_pending_bits(true)
          elsif @low >= HALF
            output_bit(true)
            output_pending_bits(false)
            @low -= HALF
            @high -= HALF
          elsif @low >= QUARTER && @high < THREE_QUARTERS
            @pending_bits += 1
            @low -= QUARTER
            @high -= QUARTER
          else
            break
          end
          @low = (@low << 1) & MASK
          @high = ((@high << 1) | 1) & MASK
        end
        nil
      end

      def finish
        @pending_bits += 1
        if @low < QUARTER
          output_bit(false)
          output_pending_bits(true)
        else
          output_bit(true)
          output_pending_bits(false)
        end
        nil
      end

      private

      def output_pending_bits(bit_value)
        @pending_bits.times { output_bit(bit_value) }
        @pending_bits = 0
      end

      def output_bit(bit_value)
        @bit_output_stream.write_bit(bit_value ? Bit::TRUE : Bit::FALSE)
      end
    end

    class Decoder
      def initialize(bit_input_stream)
        raise InvalidArgumentError, "Bit input stream must not be null." if bit_input_stream.nil?

        @bit_input_stream = bit_input_stream
        @low = 0
        @high = MASK
        code = 0
        32.times do
          code = ((code << 1) | bit_input_stream.read_bit.to_i) & MASK
        end
        @code = code
      end

      def value(total)
        Support.validate_total(total)
        range = @high - @low + 1
        difference = Support.wrap64(Support.wrap64(@code - @low) + 1)
        numerator = Support.wrap64(Support.wrap64(difference * total) - 1)
        Support.trunc_div(numerator, range)
      end

      def update(symbol_low, symbol_high, total)
        Support.validate_interval(symbol_low, symbol_high, total)
        range = @high - @low + 1
        new_low = Support.wrap64(
          @low + Support.trunc_div(Support.wrap64(range * symbol_low), total)
        )
        new_high = Support.wrap64(
          @low + Support.trunc_div(Support.wrap64(range * symbol_high), total) - 1
        )
        @low = new_low
        @high = new_high

        loop do
          if @high < HALF
            # No offset adjustment needed.
          elsif @low >= HALF
            @low -= HALF
            @high -= HALF
            @code -= HALF
          elsif @low >= QUARTER && @high < THREE_QUARTERS
            @low -= QUARTER
            @high -= QUARTER
            @code -= QUARTER
          else
            break
          end
          @low = (@low << 1) & MASK
          @high = ((@high << 1) | 1) & MASK
          @code = ((@code << 1) | @bit_input_stream.read_bit.to_i) & MASK
        end
        nil
      end
    end
  end
end
