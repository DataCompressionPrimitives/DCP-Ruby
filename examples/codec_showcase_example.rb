# frozen_string_literal: true

require "dcp"
require_relative "example_streams"

module DCP
  module Examples
    module CodecShowcaseExample
      SENTENCE = "Data compression primitives: streaming codecs, symbols and math. "

      ShowcaseRow = Struct.new(
        :name, :input_bytes, :encoded_bytes, :round_trip,
        keyword_init: true
      )

      module_function

      def sample_payload
        (SENTENCE * 120).b
      end

      def codecs
        [
          HuffmanCodec.new,
          CanonicalHuffmanCodec.new,
          RangeCodec.new,
          LzCodec.new,
          LzwCodec.new,
          BrotliCodec.new,
          SnappyCodec.new,
          ZstandardCodec.new
        ]
      end

      def extended_codecs
        [
          TunstallCodec.new,
          PpmCodec.new,
          AcbCodec.new,
          CtwCodec.new,
          BpeCodec.new,
          AnsCodec.new,
          AdaptiveHuffmanCodec.new,
          InterleavedAnsCodec.new
        ]
      end

      def run
        input_bytes = sample_payload
        codecs.map do |codec|
          encoded = ExampleStreams.encode(codec, input_bytes)
          decoded = ExampleStreams.decode(codec, encoded, input_bytes.bytesize)
          ShowcaseRow.new(
            name: codec.class.name.split("::").last,
            input_bytes: input_bytes.bytesize,
            encoded_bytes: encoded.bytesize,
            round_trip: decoded == input_bytes
          )
        end
      end
    end

    ShowcaseRow = CodecShowcaseExample::ShowcaseRow
  end
end
