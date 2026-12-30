# frozen_string_literal: true

require "dcp"
require_relative "example_streams"

module DCP
  module Examples
    module SharedDictionaryTelemetryExample
      FRAME_SIZE = 4096
      FRAME_COUNT = 4
      UPDATE_WIDTH = 24

      SharedDictionaryTelemetryResult = Struct.new(
        :dictionary_bytes, :frame_count, :raw_frame_bytes,
        :encoded_frame_bytes, :full_frame_encoded_bytes, :wire_bytes,
        :round_trip,
        keyword_init: true
      )
      Result = SharedDictionaryTelemetryResult

      module_function

      def run
        dictionary = Array.new(FRAME_SIZE) { |index| 40 + ((index % 16) * 3) }.pack("C*")
        frames = []
        residuals = []
        update_start = FRAME_SIZE - UPDATE_WIDTH
        FRAME_COUNT.times do |frame|
          frame_bytes = dictionary.bytes
          residual_bytes = Array.new(FRAME_SIZE, 0)
          start = (frame * 53) % (update_start + 1)
          UPDATE_WIDTH.times do |offset|
            index = start + offset
            delta = ((index * 3 + frame) % 7) - 3
            frame_bytes[index] = (dictionary.getbyte(index) + delta) & 0xFF
            residual_bytes[index] = delta & 0xFF
          end
          frames << frame_bytes.pack("C*")
          residuals << residual_bytes.pack("C*")
        end

        encoded_frame_bytes = 0
        full_frame_encoded_bytes = 0
        round_trip = true
        hint = SharedDictionaryHint.new(dictionary, FRAME_SIZE)
        FRAME_COUNT.times do |frame|
          codec = (frame & 1).zero? ? DczCodec.new : DcbCodec.new
          encoded = ExampleStreams.encode_with_hint(codec, hint, residuals[frame])
          encoded_frame_bytes += encoded.bytesize
          full_encoded = ExampleStreams.encode_with_hint(codec, hint, frames[frame])
          full_frame_encoded_bytes += full_encoded.bytesize
          decoded_residual = ExampleStreams.decode_with_hint(codec, hint, encoded)
          reconstructed = Array.new(FRAME_SIZE) do |index|
            (dictionary.getbyte(index) + signed_byte(decoded_residual.getbyte(index))) & 0xFF
          end.pack("C*")
          round_trip &&= frames[frame] == reconstructed
        end

        raw_frame_bytes = FRAME_COUNT * FRAME_SIZE
        SharedDictionaryTelemetryResult.new(
          dictionary_bytes: dictionary.bytesize,
          frame_count: FRAME_COUNT,
          raw_frame_bytes: raw_frame_bytes,
          encoded_frame_bytes: encoded_frame_bytes,
          full_frame_encoded_bytes: full_frame_encoded_bytes,
          wire_bytes: dictionary.bytesize + encoded_frame_bytes,
          round_trip: round_trip
        )
      end

      def signed_byte(value)
        value >= 128 ? value - 256 : value
      end
      private_class_method :signed_byte
    end

    SharedDictionaryTelemetryResult = SharedDictionaryTelemetryExample::SharedDictionaryTelemetryResult
  end
end
