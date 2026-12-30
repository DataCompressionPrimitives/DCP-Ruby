# frozen_string_literal: true

module DCP
  class StreamDeltaEncoder
    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Stream delta")
      previous = 0
      length.times do
        current = input.read_byte & Constants::MAXIMUM_SYMBOL_VALUE
        output.write_byte((current - previous) & Constants::MAXIMUM_SYMBOL_VALUE)
        previous = current
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Stream delta")
      previous = 0
      length.times do
        previous = (previous + (input.read_byte & Constants::MAXIMUM_SYMBOL_VALUE)) &
                   Constants::MAXIMUM_SYMBOL_VALUE
        output.write_byte(previous)
      end
      nil
    end
  end
end
