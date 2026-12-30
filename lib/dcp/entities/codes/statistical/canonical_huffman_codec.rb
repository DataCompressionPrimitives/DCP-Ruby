# frozen_string_literal: true

require_relative "base"
require_relative "canonical_huffman"

module DCP
  class CanonicalHuffmanCodec
    include ByteCodec
    include BufferingBitStreamCodec

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Canonical Huffman")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      frequencies = Array.new(Constants::SYMBOL_COUNT, 0)
      data.each_byte { |value| frequencies[value & 0xFF] += 1 }
      symbols = []
      weights = []
      Constants::SYMBOL_COUNT.times do |symbol|
        next unless frequencies[symbol] > 0

        symbols << symbol
        weights << frequencies[symbol]
      end
      table = CanonicalHuffman.build(symbols, weights, CanonicalHuffman::MAXIMUM_CODE_BITS)
      BitStreamCodecSupport.write_unsigned(output, table.symbol_count, 32)
      table.symbol_count.times do |entry|
        BitStreamCodecSupport.write_unsigned(output, table.symbol_at(entry), 8)
        BitStreamCodecSupport.write_unsigned(output, table.length_at(entry), 16)
      end
      data.each_byte { |value| table.write_symbol(output, value & 0xFF) }
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Canonical Huffman")
      return nil if length.zero?

      symbol_count = BitStreamCodecSupport.read_unsigned(input, 32)
      if symbol_count < 1 || symbol_count > 256
        raise InvalidArgumentError,
              "Canonical Huffman symbol count out of range: #{symbol_count}"
      end
      symbols = Array.new(symbol_count)
      lengths = Array.new(symbol_count)
      symbol_count.times do |index|
        symbols[index] = BitStreamCodecSupport.read_unsigned(input, 8)
        lengths[index] = BitStreamCodecSupport.read_unsigned(input, 16)
      end
      table = CanonicalHuffman.from_code_lengths(symbols, lengths)
      length.times { output.write_byte(table.read_symbol(input)) }
      nil
    end
  end
end
