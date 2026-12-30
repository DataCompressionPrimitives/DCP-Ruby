# frozen_string_literal: true

require_relative "base"
require_relative "canonical_huffman"

module DCP
  class AdaptiveHuffmanCodec
    include ByteCodec

    SYMBOL_COUNT = 256

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Adaptive Huffman")
      weights = Array.new(SYMBOL_COUNT, 1)
      symbols = (0...SYMBOL_COUNT).to_a
      length.times do
        symbol = input.read_byte & 0xFF
        table = CanonicalHuffman.build(symbols, weights, CanonicalHuffman::MAXIMUM_CODE_BITS)
        table.write_symbol(output, symbol)
        weights[symbol] += 1
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Adaptive Huffman")
      weights = Array.new(SYMBOL_COUNT, 1)
      symbols = (0...SYMBOL_COUNT).to_a
      length.times do
        table = CanonicalHuffman.build(symbols, weights, CanonicalHuffman::MAXIMUM_CODE_BITS)
        symbol = table.read_symbol(input)
        output.write_byte(symbol)
        weights[symbol] += 1
      end
      nil
    end
  end
end
