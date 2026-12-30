# frozen_string_literal: true

require_relative "base"

module DCP
  class ArithmeticCodec
    include ByteCodec

    TOTAL_FREQUENCY_WIDTH = 32

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Arithmetic")
      return nil if length.zero?

      model = AdaptiveFrequencyModel.new
      encoder = ArithmeticCodingEngine::Encoder.new(output)
      length.times do
        symbol = input.read_byte & 0xFF
        symbol_low = model.cumulative(symbol)
        symbol_high = symbol_low + model.frequency(symbol)
        encoder.encode(symbol_low, symbol_high, model.total)
        model.update(symbol)
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, TOTAL_FREQUENCY_WIDTH)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Arithmetic")
      return nil if length.zero?

      model = AdaptiveFrequencyModel.new
      decoder = ArithmeticCodingEngine::Decoder.new(input)
      length.times do
        value = decoder.value(model.total)
        symbol = model.symbol_for_value(value)
        symbol_low = model.cumulative(symbol)
        symbol_high = symbol_low + model.frequency(symbol)
        decoder.update(symbol_low, symbol_high, model.total)
        model.update(symbol)
        output.write_byte(symbol)
      end
      nil
    end
  end
end
