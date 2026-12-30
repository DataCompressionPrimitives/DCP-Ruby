# frozen_string_literal: true

require_relative "base"
require_relative "prefix_codec_support"

module DCP
  class HuffmanCodec
    include ByteCodec
    include BufferingBitStreamCodec

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "HuffmanCodec")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      PrefixCodecSupport.encode_payload(output, data, build_tree(data))
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "HuffmanCodec")
      PrefixCodecSupport.decode_payload(input, output, length)
      nil
    end

    private

    def build_tree(data)
      frequencies = Array.new(Constants::SYMBOL_COUNT, 0)
      data.each_byte { |symbol| frequencies[symbol & 0xFF] += 1 }
      PrefixCodecSupport.build_tree_from_frequencies(frequencies)
    end
  end
end
