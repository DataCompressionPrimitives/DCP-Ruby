# frozen_string_literal: true

module DCP
  class RunLengthCodec
    MAXIMUM_RUN_LENGTH = 65_535

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Run-length")
      return if length.zero?

      remaining = length
      current_symbol = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
      run_length = 1
      remaining -= 1
      while remaining.positive?
        next_symbol = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        remaining -= 1
        if next_symbol == current_symbol && run_length < MAXIMUM_RUN_LENGTH
          run_length += 1
        else
          emit_run(output, current_symbol, run_length)
          current_symbol = next_symbol
          run_length = 1
        end
      end
      emit_run(output, current_symbol, run_length)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Run-length")
      produced = 0
      while produced < length
        symbol = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        run_length = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_SHORT)
        raise InvalidArgumentError, "Run length zero is invalid." if run_length < 1
        if produced + run_length > length
          raise InvalidArgumentError, "Run length exceeds hinted output size."
        end

        run_length.times { output.write_byte(symbol) }
        produced += run_length
      end
      nil
    end

    private

    def emit_run(output, symbol, run_length)
      BitStreamCodecSupport.write_unsigned(output, symbol, Constants::BITS_IN_A_BYTE)
      BitStreamCodecSupport.write_unsigned(output, run_length, Constants::BITS_IN_A_SHORT)
    end
  end
end
