# frozen_string_literal: true

module DCP
  class DczCodec
    MAGIC = [0x5E, 0x2A, 0x4D, 0x18, 0x20, 0x00, 0x00, 0x00].pack("C*").freeze

    def encode_to(output, input, hint)
      DictionaryCodecSupport.encode(output, input, hint, ZstandardCodec.new, MAGIC)
      nil
    end

    def decode_from(input, output, hint)
      DictionaryCodecSupport.decode(input, output, hint, ZstandardCodec.new, MAGIC)
      nil
    end
  end
end
