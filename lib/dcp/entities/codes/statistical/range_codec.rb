# frozen_string_literal: true

require_relative "base"

module DCP
  class RangeCodec
    include ByteCodec

    TOP = 1 << 24
    BOT = 1 << 16
    MASK = 0xFFFFFFFF

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Range")
      return nil if length.zero?

      model = AdaptiveFrequencyModel.new
      low = 0
      range_value = MASK
      length.times do
        symbol = input.read_byte & 0xFF
        symbol_low = model.cumulative(symbol)
        symbol_high = symbol_low + model.frequency(symbol)
        range_value /= model.total
        low = (low + (symbol_low * range_value)) & MASK
        range_value = (range_value * (symbol_high - symbol_low)) & MASK
        loop do
          shifted_range = (low + range_value) & MASK
          top_bits = (low ^ shifted_range) & MASK
          if top_bits < TOP
            # Normalize.
          elsif range_value < BOT
            range_value = (-low) & (BOT - 1)
          else
            break
          end
          output.write_byte((low >> 24) & 0xFF)
          range_value = (range_value << 8) & MASK
          low = (low << 8) & MASK
        end
        model.update(symbol)
      end
      4.times do
        output.write_byte((low >> 24) & 0xFF)
        low = (low << 8) & MASK
      end
      4.times { output.write_byte(0) }
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Range")
      return nil if length.zero?

      model = AdaptiveFrequencyModel.new
      code = 0
      4.times do
        code = ((code << 8) | (input.read_byte & 0xFF)) & MASK
      end
      low = 0
      range_value = MASK
      length.times do
        range_value /= model.total
        offset = (code - low) & MASK
        value = offset / range_value
        symbol = model.symbol_for_value(value)
        symbol_low = model.cumulative(symbol)
        symbol_high = symbol_low + model.frequency(symbol)
        low = (low + (symbol_low * range_value)) & MASK
        range_value = (range_value * (symbol_high - symbol_low)) & MASK
        loop do
          shifted_range = (low + range_value) & MASK
          top_bits = (low ^ shifted_range) & MASK
          if top_bits < TOP
            # Normalize.
          elsif range_value < BOT
            range_value = (-low) & (BOT - 1)
          else
            break
          end
          code = ((code << 8) | (input.read_byte & 0xFF)) & MASK
          range_value = (range_value << 8) & MASK
          low = (low << 8) & MASK
        end
        output.write_byte(symbol)
        model.update(symbol)
      end
      nil
    end
  end
end
