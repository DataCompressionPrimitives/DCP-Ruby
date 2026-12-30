# frozen_string_literal: true

module DCP
  class VaricodeCodec
    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Varicode")
      length.times do
        value = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        EliasGammaInteger.new(value).write_to(output)
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Varicode")
      length.times do
        value = EliasGammaInteger.read_from(input).value
        if value.negative? || value > Constants::MAXIMUM_SYMBOL_VALUE
          raise InvalidArgumentError, "Varicode symbol out of range: #{value}"
        end

        BitStreamCodecSupport.write_unsigned(output, value, Constants::BITS_IN_A_BYTE)
      end
      nil
    end
  end
end
