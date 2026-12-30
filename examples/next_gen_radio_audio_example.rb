# frozen_string_literal: true

require "dcp"
require_relative "example_metrics"
require_relative "mp3_audio_example"

module DCP
  module Examples
    module NextGenRadioAudioExample
      NextGenRadioResult = Struct.new(
        :rvq_stages, :rvq_relative_error,
        :semantic_scales, :semantic_relative_error, :semantic_frame_round_trip,
        :semantic_layer_errors, :semantic_prefix_unread_bytes,
        :vocoder_sinusoids, :vocoder_snr, :vocoder_coded_snr,
        :aprs_telemetry, :aprs_decoded,
        :ft8_valid, :ft8_corrupt_rejected,
        :ldpc_valid, :ldpc_corrupt_rejected,
        :fountain_blocks, :fountain_lt_decoded,
        keyword_init: true
      )
      Result = NextGenRadioResult

      module_function

      def run
        samples = Mp3AudioExample.sample_audio(8000, 576)
        frame = samples.map { |sample| sample / 32_768.0 }
        spectrum = DiscreteCosineTransform.forward(frame)
        vector = [spectrum[0], spectrum[1]].map { |value| to_float32(value) }
        normalized = as_float32_vector(FactorizedRvq.normalize(vector))

        stage = Array.new(8) do |direction|
          angle = direction * Math::PI / 4.0
          [to_float32(Math.cos(angle)), to_float32(Math.sin(angle))]
        end
        codebooks = [stage, stage, stage, stage]
        rvq = FactorizedRvq.quantize(normalized, codebooks)
        reconstructed = as_float32_vector(FactorizedRvq.reconstruct(rvq.indices, codebooks))
        rvq_relative_error = ExampleMetrics.relative_error(normalized, reconstructed)

        coarse_semantic = [[1.0, 0.0], [0.0, 1.0]]
        semantic_vector = [
          to_float32(normalized[0] * 2.0),
          to_float32(normalized[1] * 2.0)
        ]
        semantic_scales = [[stage], [stage]]
        semantic_frame = SemanticAudioRvq.quantize_frame(
          semantic_vector,
          coarse_semantic,
          semantic_scales
        )
        semantic_reconstructed = as_float32_vector(
          SemanticAudioRvq.reconstruct(semantic_frame, coarse_semantic, semantic_scales)
        )
        output = ByteArrayBitOutputStream.new
        SemanticAudioRvq.write_frame(output, semantic_frame)
        semantic_frame_bytes = output.to_bytes
        decoded = SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new(semantic_frame_bytes))
        decoded_reconstruction = as_float32_vector(
          SemanticAudioRvq.reconstruct(decoded, coarse_semantic, semantic_scales)
        )
        semantic_frame_round_trip = semantic_reconstructed == decoded_reconstruction

        semantic_layer_errors = []
        semantic_prefix_unread_bytes = 0
        (semantic_scales.length + 1).times do |layer|
          hint = ProgressiveHint.with_limits(2, nil, layer)
          prefix_input = ByteArrayBitInputStream.new(semantic_frame_bytes)
          prefix = SemanticAudioRvq.read_frame(prefix_input, hint)
          prefix_reconstruction = as_float32_vector(
            SemanticAudioRvq.reconstruct(prefix, coarse_semantic, semantic_scales, hint)
          )
          semantic_layer_errors << ExampleMetrics.relative_error(
            semantic_vector,
            prefix_reconstruction
          )
          semantic_prefix_unread_bytes = prefix_input.available if layer == 1
        end

        vocoder_input = Mp3AudioExample.sample_audio(8000, 256)
        vocoder_frame = SinusoidalVocoder.analyze(vocoder_input, 8000, 3)
        vocoder_synthesized = SinusoidalVocoder.synthesize(vocoder_frame)
        vocoder_snr = ExampleMetrics.snr(vocoder_input, vocoder_synthesized)
        vocoder_output = ByteArrayBitOutputStream.new
        SinusoidalVocoder.encode_to(vocoder_output, vocoder_frame)
        decoded_vocoder = SinusoidalVocoder.decode_from(
          ByteArrayBitInputStream.new(vocoder_output.to_bytes)
        )
        coded_synthesized = SinusoidalVocoder.synthesize(decoded_vocoder)
        vocoder_coded_snr = ExampleMetrics.snr(vocoder_input, coded_synthesized)

        telemetry = AprsBase91.encode(39_123_456, 4)
        aprs_decoded = AprsBase91.decode(telemetry)

        payload = Array.new(Ft8CrcFrame::PAYLOAD_BITS, false)
        message = "CQ K1ABC".b
        Ft8CrcFrame::PAYLOAD_BITS.times do |bit|
          byte_index = (bit / 8) % message.bytesize
          payload[bit] = ((message.getbyte(byte_index) >> (7 - (bit % 8))) & 1) != 0
        end
        framed = Ft8CrcFrame.append_crc(payload)
        ft8_valid = Ft8CrcFrame.verify(framed)
        codeword = Ft8Ldpc.encode(framed)
        ldpc_valid = Ft8Ldpc.verify(codeword)
        corrupted_codeword = codeword.dup
        corrupted_codeword[173] = flip_bit(corrupted_codeword[173])
        ldpc_corrupt_rejected = !Ft8Ldpc.verify(corrupted_codeword)
        framed[0] = flip_bit(framed[0])
        ft8_corrupt_rejected = !Ft8CrcFrame.verify(framed)

        fountain_data = String.new(capacity: 600, encoding: Encoding::BINARY)
        600.times { |index| fountain_data << ((index * 31 + 7) & 0xFF) }
        block_size = 64
        block_count = (fountain_data.bytesize + block_size - 1) / block_size
        symbols = XorFountainCodec.encode(fountain_data, block_size, block_count * 5, 12_345)
        fountain_decoder = XorFountainCodec::Decoder.new(block_count, block_size)
        symbols.drop(block_count).each { |symbol| fountain_decoder.add_symbol(symbol) }
        fountain_lt_decoded = fountain_decoder.complete? &&
                              (fountain_data == fountain_decoder.decode(fountain_data.bytesize))

        NextGenRadioResult.new(
          rvq_stages: codebooks.length,
          rvq_relative_error: rvq_relative_error,
          semantic_scales: semantic_scales.length,
          semantic_relative_error: ExampleMetrics.relative_error(
            semantic_vector,
            semantic_reconstructed
          ),
          semantic_frame_round_trip: semantic_frame_round_trip,
          semantic_layer_errors: semantic_layer_errors,
          semantic_prefix_unread_bytes: semantic_prefix_unread_bytes,
          vocoder_sinusoids: vocoder_frame.sinusoids.length,
          vocoder_snr: vocoder_snr,
          vocoder_coded_snr: vocoder_coded_snr,
          aprs_telemetry: telemetry,
          aprs_decoded: aprs_decoded,
          ft8_valid: ft8_valid,
          ft8_corrupt_rejected: ft8_corrupt_rejected,
          ldpc_valid: ldpc_valid,
          ldpc_corrupt_rejected: ldpc_corrupt_rejected,
          fountain_blocks: block_count,
          fountain_lt_decoded: fountain_lt_decoded
        )
      end

      def as_float32_vector(values)
        values.map { |value| to_float32(value) }
      end
      private_class_method :as_float32_vector

      def to_float32(value)
        [value.to_f].pack("e").unpack1("e")
      end
      private_class_method :to_float32

      def flip_bit(bit)
        bit.true? ? Bit::FALSE : Bit::TRUE
      end
      private_class_method :flip_bit
    end

    NextGenRadioResult = NextGenRadioAudioExample::NextGenRadioResult
  end
end
