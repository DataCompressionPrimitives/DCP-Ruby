# frozen_string_literal: true

module DCP
  class DcbCodec
    MAGIC = [0xFF, 0x44, 0x43, 0x42].pack("C*").freeze

    def encode_to(output, input, hint)
      DictionaryCodecSupport.encode(output, input, hint, BrotliCodec.new, MAGIC)
      nil
    end

    def decode_from(input, output, hint)
      DictionaryCodecSupport.decode(input, output, hint, BrotliCodec.new, MAGIC)
      nil
    end
  end
end
