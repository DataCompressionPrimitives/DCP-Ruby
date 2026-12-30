# frozen_string_literal: true

module DCP
  class MoveToFrontCodec
    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "MTF")
      list = Array(0...256)
      length.times do
        symbol = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        position = find_position(list, symbol)
        BitStreamCodecSupport.write_unsigned(output, position, Constants::BITS_IN_A_BYTE)
        move_to_front(list, position)
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "MTF")
      list = Array(0...256)
      length.times do
        position = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        symbol = list[position]
        BitStreamCodecSupport.write_unsigned(output, symbol, Constants::BITS_IN_A_BYTE)
        move_to_front(list, position)
      end
      nil
    end

    private

    def find_position(list, symbol)
      index = list.index(symbol)
      return index unless index.nil?

      raise InvalidArgumentError, "Symbol not found in table. Symbol: #{symbol}"
    end

    def move_to_front(list, position)
      symbol = list[position]
      position.downto(1) { |index| list[index] = list[index - 1] }
      list[0] = symbol
    end
  end
end
