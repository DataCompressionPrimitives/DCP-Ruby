# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../examples/support"
require_relative "../../examples/example_metrics"
require_relative "../../examples/example_streams"
require_relative "../../examples/dna"
require_relative "../../examples/mp3_audio_example"
require_relative "../../examples/siren_coordinate_example"
require_relative "../../examples/tensor_train_coordinate_example"
require_relative "../../examples/next_gen_radio_audio_example"
require_relative "../../examples/shared_dictionary_telemetry_example"
require_relative "../../examples/codec_showcase_example"

class CoreExamplesTest < Minitest::Test
  include DCP::Examples

  def test_example_metrics_psnr_snr_and_relative_error
    identical_image = [10, 20, 30, 40]
    assert_equal Float::INFINITY, ExampleMetrics.psnr(identical_image, identical_image)
    noisy_image = [12, 18, 33, 37]
    psnr = ExampleMetrics.psnr(identical_image, noisy_image)
    assert psnr.finite? && psnr.positive?
    assert_raises(DCP::InvalidArgumentError) do
      ExampleMetrics.psnr(identical_image, [1, 2])
    end
    assert_raises(DCP::InvalidArgumentError) { ExampleMetrics.psnr(nil, identical_image) }
    assert_predicate ExampleMetrics.psnr([], []), :nan?

    original_audio = [100, -100, 200]
    reconstructed_audio = [110, -90, 190]
    snr = ExampleMetrics.snr(original_audio, reconstructed_audio)
    assert snr.finite? && snr.positive?
    assert_equal Float::INFINITY, ExampleMetrics.snr(original_audio, original_audio)
    assert_raises(DCP::InvalidArgumentError) do
      ExampleMetrics.snr(original_audio, [100, -100])
    end
    assert_raises(DCP::InvalidArgumentError) { ExampleMetrics.snr(original_audio, nil) }

    expected = [1.0, 2.0]
    assert_equal 0.0, ExampleMetrics.relative_error(expected, expected)
    assert ExampleMetrics.relative_error(expected, [1.5, 1.5]).positive?
    assert_equal 0.0, ExampleMetrics.relative_error([0.0, 0.0], [1.0, 1.0])
    assert_raises(DCP::InvalidArgumentError) do
      ExampleMetrics.relative_error(expected, [1.0])
    end
    assert_raises(DCP::InvalidArgumentError) { ExampleMetrics.relative_error(nil, expected) }
  end

  def test_example_streams_encode_and_decode_with_range_codec
    payload = "example streams payload ".b * 4
    codec = DCP::RangeCodec.new
    encoded = ExampleStreams.encode(codec, payload)
    assert_equal payload, ExampleStreams.decode(codec, encoded, payload.bytesize)
    assert_equal payload,
                 ExampleStreams.decode_with_hint(
                   codec,
                   payload.bytesize,
                   ExampleStreams.encode_with_hint(codec, payload.bytesize, payload)
                 )
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.encode(codec, nil) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.encode(nil, payload) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.decode(codec, nil, 0) }
  end

  def test_example_streams_int_varints_reuse_base128_encoding
    values = [-(1 << 31), -1000, -1, 0, 1, 127, 128, 16_384, (1 << 31) - 1]
    encoded = ExampleStreams.to_varints(values)
    assert_equal values, ExampleStreams.from_varints(encoded, values.length)

    stream = +"".b
    values.each { |value| ExampleStreams.write_varint(stream, value) }
    assert_equal encoded, stream

    position = 0
    decoded = []
    values.each do |_value|
      value, position = ExampleStreams.read_varint(encoded, position)
      decoded << value
    end
    assert_equal values, decoded
    assert_equal encoded.bytesize, position

    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.to_varints([1 << 31]) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.to_varints([-(1 << 31) - 1]) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.to_varints([1.5]) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.to_varints(nil) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.from_varints(nil, 1) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.from_varints("".b, -1) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.from_varints("\x80".b, 1) }
    assert_raises(DCP::InvalidArgumentError) do
      ExampleStreams.from_varints([0x80, 0x80, 0x80, 0x80, 0x80, 0].pack("C*"), 1)
    end
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.write_varint(nil, 1) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.read_varint(nil, 0) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.read_varint("\x01".b, 1) }
    assert_raises(DCP::InvalidArgumentError) { ExampleStreams.read_varint("".b, 0) }
  end

  def test_dna_tp53_symbolic_compression
    fragment = DnaCompressionExample::TP53_FRAGMENT
    encoded = DnaCompressionExample.encode(fragment)
    assert_equal fragment, DnaCompressionExample.decode(encoded)
    symbols = DnaCompressionExample.strand(fragment)
    assert_same DNASymbol::C, symbols[0]
    assert encoded.bytesize < fragment.length / 2

    summary = DnaCompressionExample.run
    assert summary.round_trip
    assert_equal fragment.length, summary.bases
    assert_equal encoded.bytesize, summary.encoded_bytes
    assert_equal 500, fragment.length
  end

  def test_dna_multiton_uniqueness_and_reverse_mapping
    assert_equal 0, DNASymbol::A.index_value
    assert_equal 0, DNASymbol::C.index_value
    assert_equal 0, DNASymbol::A.key
    assert_equal 1, DNASymbol::C.key
    refute_same DNASymbol::A, DNASymbol::C
    refute_equal DNASymbol::A, DNASymbol::C
    assert_same DNASymbol::A, DNASymbol.from_base("A")
    assert_same DNASymbol::G, DNASymbol.from_key(2)
    assert_same DNASymbol::T, DNASymbol.from_index(3)
    assert_raises(DCP::InvalidArgumentError) { DNASymbol.from_base("X") }
    assert_raises(DCP::InvalidArgumentError) { DNASymbol.from_key(4) }

    alphabet = DNASymbol.alphabet
    assert_equal 4, alphabet.size
    assert_same DNASymbol::A, alphabet.get("A")
    assert_equal "A", alphabet.key_of(DNASymbol::A)
    assert_equal "C", alphabet.key_of(DNASymbol::C)
    assert_equal "G", alphabet.key_of(DNASymbol::G)
    assert_equal "T", alphabet.key_of(DNASymbol::T)
    assert_same DNASymbol::A, alphabet.intern("A")
    assert_equal 4, alphabet.size
    assert_equal "G", DNASymbol::G.to_s
    assert_equal "DNASymbol('T')", DNASymbol::T.inspect
  end

  def test_dna_symbol_bit_serialization_and_empty_single_strands
    output = DCP::ByteArrayBitOutputStream.new
    "ACGT".each_char { |base| DNASymbol.from_base(base).write_to(output) }
    input_stream = DCP::ByteArrayBitInputStream.new(output.to_bytes)
    decoded = Array.new(4) { DNASymbol.read_from(input_stream) }
    assert_equal [DNASymbol::A, DNASymbol::C, DNASymbol::G, DNASymbol::T], decoded

    assert_equal "", DnaCompressionExample.decode(DnaCompressionExample.encode(""))
    single = DnaCompressionExample.encode("G")
    assert_equal "G", DnaCompressionExample.decode(single)
    assert_equal "G", DnaCompressionExample.bases([DNASymbol::G])
    assert_raises(DCP::InvalidArgumentError) { DnaCompressionExample.strand("AX") }
    assert_raises(DCP::InvalidArgumentError) { DnaCompressionExample.strand(nil) }
    assert_raises(DCP::InvalidArgumentError) { DnaCompressionExample.decode(nil) }
  end

  def test_mp3_style_audio_encoding_roundtrip
    original = Mp3AudioExample.sample_audio(8000, Mp3AudioExample::FRAME_SIZE * 4)
    encoded = Mp3AudioExample.encode(original)
    decoded = Mp3AudioExample.decode(encoded)
    assert_equal original.length, decoded.length
    snr = Mp3AudioExample.snr(original, decoded)
    assert_operator snr, :>, 20.0, "Audio SNR too low: #{snr}"
    assert_operator encoded.bytesize, :<, original.length * 2

    summary = Mp3AudioExample.run
    assert_equal original.length, summary.samples
    assert_equal original.length * 2, summary.raw_pcm_bytes
    assert_operator summary.encoded_bytes, :>, 0
    assert_operator summary.snr, :>, 20.0
  end

  def test_mp3_style_audio_on_public_speech_commands_wav
    wav = Support.read_fixture("public/speech-commands/bed.wav")
    original = Mp3AudioExample.read_mono_wav(wav)
    assert_operator original.length, :>, 1000
    encoded = Mp3AudioExample.encode(original)
    decoded = Mp3AudioExample.decode(encoded)
    assert_equal original.length, decoded.length
    snr = Mp3AudioExample.snr(original, decoded)
    assert_operator snr, :>, 15.0, "Public WAV audio SNR too low: #{snr}"
    assert_operator encoded.bytesize, :<, original.length * 2
  end

  def test_mp3_audio_validation_errors
    assert_raises(DCP::InvalidArgumentError) do
      Mp3AudioExample.decode("BADMAGIC".b + ("\x00".b * 4))
    end
    assert_raises(DCP::InvalidArgumentError) { Mp3AudioExample.read_mono_wav("RIFF".b) }
    assert_raises(DCP::InvalidArgumentError) do
      Mp3AudioExample.read_mono_wav("RIFF".b + ("\x00".b * 8))
    end
    assert_raises(DCP::InvalidArgumentError) { Mp3AudioExample.encode(nil) }
    assert_raises(DCP::InvalidArgumentError) { Mp3AudioExample.decode(nil) }
  end

  def test_siren_training_improves_loss
    model = SirenCoordinateExample.train
    assert_operator model.final_loss, :<, model.initial_loss
    assert_predicate model.evaluate(0.25), :finite?
    assert_equal 48, model.parameter_count
    assert_equal 16, model.input_weights.bytesize
    assert_equal 16, model.input_biases.bytesize
    assert_equal 16, model.output_weights.bytesize

    summary = SirenCoordinateExample.run
    assert_equal 48, summary.parameters
    assert_operator summary.final_loss, :<, summary.initial_loss
    assert_predicate summary.sample, :finite?
    assert_in_delta Math.sin(Math::PI * 0.25), summary.target, 1.0e-12
  end

  def test_quantized_tensor_train_coordinate_queries
    result = TensorTrainCoordinateExample.run
    assert_equal 16, result.grid_size
    assert_equal 96, result.parameter_count
    assert_operator result.packed_bytes, :>, 0
    assert_equal 6, result.query_count
    assert result.pack_round_trip
    assert_operator result.max_abs_error, :<, 0.5,
                    "Expected useful INT4 coordinate approximation: #{result.max_abs_error}"
    assert_operator result.core_versus_dense_error, :<, 1.0e-9,
                    "Core query should agree with dense contraction: #{result.core_versus_dense_error}"
  end

  def test_next_gen_radio_audio_showcase
    result = NextGenRadioAudioExample.run
    assert_equal 4, result.rvq_stages
    assert_operator result.rvq_relative_error, :>=, 0.0
    assert_operator result.rvq_relative_error, :<, 0.5
    assert_equal 39_123_456, result.aprs_decoded
    assert_equal "TtM)", result.aprs_telemetry
    assert result.ft8_valid
    assert result.ft8_corrupt_rejected
    assert_equal 2, result.semantic_scales
    assert_operator result.semantic_relative_error, :<, 0.5
    assert result.semantic_frame_round_trip
    assert_equal result.semantic_scales + 1, result.semantic_layer_errors.length
    assert_operator result.semantic_layer_errors[0], :>,
                    result.semantic_layer_errors[result.semantic_scales]
    assert_equal result.semantic_relative_error,
                 result.semantic_layer_errors[result.semantic_scales]
    assert_operator result.semantic_prefix_unread_bytes, :>, 0
    assert_operator result.vocoder_sinusoids, :>, 0
    assert_operator result.vocoder_snr, :>, 10.0, "Vocoder SNR too low: #{result.vocoder_snr}"
    assert_operator result.vocoder_coded_snr, :>, 8.0,
                    "Coded vocoder SNR too low: #{result.vocoder_coded_snr}"
    assert result.ldpc_valid
    assert result.ldpc_corrupt_rejected
    assert_equal 10, result.fountain_blocks
    assert result.fountain_lt_decoded
  end

  def test_incremental_telemetry_frames_share_one_dictionary
    result = SharedDictionaryTelemetryExample.run
    assert_equal 4, result.frame_count
    assert_equal 4096, result.dictionary_bytes
    assert result.round_trip
    assert_operator result.encoded_frame_bytes, :>, 0
    assert_operator result.full_frame_encoded_bytes, :>, result.encoded_frame_bytes
    assert_equal 4 * 4096, result.raw_frame_bytes
    assert_equal result.dictionary_bytes + result.encoded_frame_bytes, result.wire_bytes
  end

  def test_codec_showcase_core_codecs_roundtrip_public_jpeg
    payload = Support.read_fixture("public/libjpeg-turbo/testorig.jpg")
    compressed = 0
    CodecShowcaseExample.codecs.each do |codec|
      encoded = ExampleStreams.encode(codec, payload)
      decoded = ExampleStreams.decode(codec, encoded, payload.bytesize)
      assert_equal payload, decoded, codec.class.name
      compressed += 1 if encoded.bytesize < payload.bytesize
    end
    assert_operator compressed, :>=, 1, "Expected a codec to compress a real JPEG fixture"
  end

  def test_codec_showcase_core_codecs_roundtrip_synthetic_payload
    payload = CodecShowcaseExample.sample_payload
    CodecShowcaseExample.codecs.each do |codec|
      encoded = ExampleStreams.encode(codec, payload)
      decoded = ExampleStreams.decode(codec, encoded, payload.bytesize)
      assert_equal payload, decoded, codec.class.name
    end
    rows = CodecShowcaseExample.run
    assert_equal 8, rows.length
    assert rows.all? { |row| row.is_a?(CodecShowcaseExample::ShowcaseRow) }
    assert rows.all?(&:round_trip)
    assert rows.all? { |row| row.input_bytes == payload.bytesize }
    assert_equal(
      %w[
        HuffmanCodec
        CanonicalHuffmanCodec
        RangeCodec
        LzCodec
        LzwCodec
        BrotliCodec
        SnappyCodec
        ZstandardCodec
      ],
      rows.map(&:name)
    )
  end

  def test_codec_showcase_extended_codecs_roundtrip_realistic_text
    payload = (
      "Extended codecs: Tunstall, PPM, ACB, CTW, BPE, ANS, adaptive Huffman and " \
      "interleaved ANS compress symbolic and textual streams. "
    ).b
    CodecShowcaseExample.extended_codecs.each do |codec|
      encoded = ExampleStreams.encode(codec, payload)
      decoded = ExampleStreams.decode(codec, encoded, payload.bytesize)
      assert_equal payload, decoded, codec.class.name
    end
  end

  def test_real_format_mp4_fixture_signature_and_codecs
    file_bytes = Support.read_fixture("public/videolan/90rotation.mp4")
    assert_operator file_bytes.bytesize, :>, 1000
    assert_equal "ftyp", file_bytes.byteslice(4, 4)
    roundtrip_with_core_codecs(file_bytes)
  end

  def test_real_format_vvc_fixture_signature_and_codecs
    file_bytes = Support.read_fixture("public/videolan/bbb_360p.vvc")
    assert_operator file_bytes.bytesize, :>, 1000
    assert file_bytes.include?("\x00\x00\x00\x01".b)
    roundtrip_with_core_codecs(file_bytes)
  end

  def test_real_format_jpeg2000_fixture_signature_and_codecs
    file_bytes = Support.read_fixture("public/openjpeg/gray.j2k")
    assert_operator file_bytes.bytesize, :>, 20
    assert_equal 0xFF, file_bytes.getbyte(0)
    assert_equal 0x4F, file_bytes.getbyte(1)
    roundtrip_with_core_codecs(file_bytes)
  end

  private

  def roundtrip_with_core_codecs(payload)
    codecs = [
      DCP::RangeCodec.new,
      DCP::LzCodec.new,
      DCP::LzwCodec.new,
      DCP::CanonicalHuffmanCodec.new,
      DCP::AnsCodec.new
    ]
    codecs.each do |codec|
      encoded = ExampleStreams.encode(codec, payload)
      decoded = ExampleStreams.decode(codec, encoded, payload.bytesize)
      assert_equal payload, decoded, codec.class.name
    end
  end
end
