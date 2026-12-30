# frozen_string_literal: true

require_relative "test_helper"
require "digest/sha2"
require "zlib"
require "dcp/entities/entropy"
require "dcp/entities/integrity"
require "dcp/entities/transform"
require "dcp/entities/bit/seekable_chunk_codec"

module DcpPortTestHelpers
  class CopyCodec
    def encode_to(output, input, hint)
      length = DCP::BitStreamCodecSupport.checked_int_length(hint, "CopyCodec")
      length.times { output.write_byte(input.read_byte) }
      nil
    end

    def decode_from(input, output, hint)
      length = DCP::BitStreamCodecSupport.checked_int_length(hint, "CopyCodec")
      length.times { output.write_byte(input.read_byte) }
      nil
    end
  end

  class XorTransform
    include DCP::BitStreamTransform

    def initialize(key)
      @key = key
    end

    def forward(output, input, hint)
      length = DCP::BitStreamCodecSupport.checked_int_length(hint, "XorTransform")
      length.times { output.write_byte((input.read_byte ^ @key) & 0xFF) }
      nil
    end

    def inverse(output, input, hint)
      forward(output, input, hint)
    end
  end

  class AddTransform
    include DCP::BitStreamTransform

    def initialize(key)
      @key = key
    end

    def forward(output, input, hint)
      length = DCP::BitStreamCodecSupport.checked_int_length(hint, "AddTransform")
      length.times { output.write_byte((input.read_byte + @key) & 0xFF) }
      nil
    end

    def inverse(output, input, hint)
      length = DCP::BitStreamCodecSupport.checked_int_length(hint, "AddTransform")
      length.times { output.write_byte((input.read_byte - @key) & 0xFF) }
      nil
    end
  end

  class UniformModel
    include DCP::LatentEntropyModel

    def initialize(alphabet_size, probability)
      @alphabet_size = alphabet_size
      @probability = probability
    end

    attr_reader :alphabet_size

    def probability(symbol)
      return 0.0 if symbol < 0 || symbol >= @alphabet_size

      @probability
    end
  end

  class BadModel
    def initialize(alphabet_size, probability)
      @alphabet_size = alphabet_size
      @probability = probability
    end

    attr_reader :alphabet_size

    def probability(_symbol)
      @probability
    end
  end

  class InlineFuture
    attr_reader :value

    def initialize(&block)
      @value = block.call
    end

    def cancel
      true
    end
  end

  class InlineExecutor
    def submit(&block)
      InlineFuture.new(&block)
    end
  end
end

class EntropyIntegrityTransformTest < Minitest::Test
  include DCP
  include DcpPortTestHelpers

  def encode(codec, data, hint = nil)
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(data), hint.nil? ? data.bytesize : hint)
    output.to_bytes
  end

  def decode(codec, data, length)
    output = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(data), output, length)
    output.to_bytes
  end

  def assert_invalid(pattern = nil)
    error = assert_raises(InvalidArgumentError) { yield }
    assert_match(pattern, error.message) if pattern
    error
  end

  def test_adaptive_frequency_model
    model = AdaptiveFrequencyModel.new
    assert_equal 256, model.total
    assert_equal [1] * 256, Array.new(256) { |symbol| model.frequency(symbol) }
    assert_equal 0, model.cumulative(0)
    assert_equal 10, model.cumulative(10)
    assert_equal 256, model.cumulative(256)
    assert_equal 0, model.symbol_for_value(0)
    assert_equal 10, model.symbol_for_value(10)
    assert_equal 255, model.symbol_for_value(255)

    model.update(0)
    assert_equal 257, model.total
    assert_equal 2, model.frequency(0)
    assert_equal 2, model.cumulative(1)
    assert_equal 0, model.symbol_for_value(1)
    assert_equal 1, model.symbol_for_value(2)

    [-1, 256].each do |bad|
      assert_raises(IndexOutOfBoundsError) { model.frequency(bad) }
      assert_raises(IndexOutOfBoundsError) { model.update(bad) }
    end
    assert_raises(IndexOutOfBoundsError) { model.cumulative(-1) }
    assert_raises(IndexOutOfBoundsError) { model.cumulative(257) }
    assert_invalid { model.symbol_for_value(257) }
    assert_invalid { model.symbol_for_value(nil) }
  end

  def test_adaptive_frequency_model_rescale
    model = AdaptiveFrequencyModel.new
    32_512.times { model.update(0) }
    assert_equal 16_512, model.total
    assert_equal 16_257, model.frequency(0)
    assert_equal 1, model.frequency(1)
    total = Array.new(256) { |symbol| model.frequency(symbol) }.sum
    assert_equal model.total, total
  end

  def test_ans_frequency_table
    counts = Array.new(256, 0)
    counts[10] = 1
    counts[20] = 3
    frequencies = AnsFrequencyTable.normalize(counts, 4)
    assert_equal 1024, frequencies[10]
    assert_equal 3072, frequencies[20]
    assert_equal 0, frequencies[0]
    assert_equal AnsFrequencyTable::TOTAL_FREQUENCY, frequencies.sum

    single = Array.new(256, 0)
    single[5] = 7
    frequencies = AnsFrequencyTable.normalize(single, 7)
    assert_equal AnsFrequencyTable::TOTAL_FREQUENCY, frequencies[5]
    assert_equal 0, frequencies[4]

    equal = Array.new(256, 0)
    equal[1] = equal[2] = equal[3] = 1
    frequencies = AnsFrequencyTable.normalize(equal, 3)
    assert_equal [1366, 1365, 1365], frequencies[1, 3]
    assert_equal AnsFrequencyTable::TOTAL_FREQUENCY, frequencies.sum

    decrement = Array.new(256, 0)
    decrement[0] = decrement[1] = 1
    frequencies = AnsFrequencyTable.normalize(decrement, 1)
    assert_equal 2048, frequencies[0]
    assert_equal 2048, frequencies[1]
    cumulative = AnsFrequencyTable.cumulative(frequencies)
    assert_equal [0, 2048, 4096], cumulative[0, 3]

    assert_raises(IndexOutOfBoundsError) { AnsFrequencyTable.normalize(counts.first(10), 4) }
    assert_raises(IndexOutOfBoundsError) { AnsFrequencyTable.cumulative([1, 2, 3]) }
    assert_invalid { AnsFrequencyTable.normalize(counts, 0) }
    assert_invalid { AnsFrequencyTable.normalize(Array.new(256, 0), 1) }
    assert_invalid { AnsFrequencyTable.normalize(counts, -1) }
    assert_invalid { AnsFrequencyTable.normalize(nil, 1) }
    bad = Array.new(256, 0)
    bad[0] = -1
    assert_invalid { AnsFrequencyTable.normalize(bad, 1) }
    assert_invalid { AnsFrequencyTable.cumulative(nil) }
  end

  def test_arithmetic_coding_engine_roundtrip_and_errors
    symbols = [0, 2, 3, 1, 0, 3, 2, 2, 1, 0, 3, 3, 1]
    output = ByteArrayBitOutputStream.new
    encoder = ArithmeticCodingEngine::Encoder.new(output)
    symbols.each { |symbol| encoder.encode(symbol, symbol + 1, 4) }
    encoder.finish
    output.write_bytes("\x00\x00\x00\x00".b)

    decoder = ArithmeticCodingEngine::Decoder.new(ByteArrayBitInputStream.new(output.to_bytes))
    symbols.each do |expected|
      value = decoder.value(4)
      assert_equal expected, value
      decoder.update(value, value + 1, 4)
    end

    invalid_output = ByteArrayBitOutputStream.new
    assert_invalid { ArithmeticCodingEngine::Encoder.new(invalid_output).encode(0, 1, 0) }
    assert_invalid { ArithmeticCodingEngine::Encoder.new(invalid_output).encode(0, 1, -1) }
    assert_invalid { ArithmeticCodingEngine::Encoder.new(invalid_output).encode(1, 1, 4) }
    assert_invalid { ArithmeticCodingEngine::Encoder.new(nil) }
    assert_invalid { ArithmeticCodingEngine::Decoder.new(nil) }
    decoder2 = ArithmeticCodingEngine::Decoder.new(ByteArrayBitInputStream.new("\x00" * 8))
    assert_invalid { decoder2.value(0) }
    assert_invalid { decoder2.update(0, 1, 0) }
    assert_invalid { decoder2.value(-1) }
  end

  def test_laplace_latent_entropy_model_and_hyperprior
    [0.0, -1.0, Float::NAN, Float::INFINITY, nil].each do |bad_scale|
      assert_invalid { LaplaceLatentEntropyModel.new(4, bad_scale) }
    end
    assert_invalid { LaplaceLatentEntropyModel.new(0, 1.0) }
    assert_invalid { LaplaceLatentEntropyModel.with_hyperprior(4, nil) }

    hyperprior = LatentHyperprior.new(2.0)
    model = LaplaceLatentEntropyModel.new(4, hyperprior)
    assert_equal 4, model.alphabet_size
    assert_equal 4, model.length
    assert_equal 4, model.size
    assert_equal 2.0, model.scale
    assert_equal 0.0, model.probability(-1)
    assert_equal 0.0, model.probability(4)
    assert_equal 1.0, model.probability(0)
    assert_in_delta Math.exp(-1.0), model.probability(2), 1e-15
    assert_equal model, LaplaceLatentEntropyModel.with_hyperprior(4, hyperprior)
    refute_equal model, Object.new
    assert_includes model.inspect, "Laplace"

    [0.0, -2.0, Float::NAN, Float::INFINITY].each do |bad|
      assert_invalid { LatentHyperprior.new(bad) }
    end
    assert_invalid { LatentHyperprior.new(nil) }
  end

  def test_latent_hyperprior_serialization_roundtrip
    hyperprior = LatentHyperprior.new(1.25)
    output = ByteArrayBitOutputStream.new
    hyperprior.write_to(output)
    encoded = output.to_bytes
    assert_equal "3ff4000000000000", encoded.unpack1("H*")
    assert_equal hyperprior, LatentHyperprior.read_from(ByteArrayBitInputStream.new(encoded))
    assert_equal 1.25, hyperprior.scale
    assert_equal hyperprior.hash, LatentHyperprior.new(1.25).hash
    assert_invalid do
      LatentHyperprior.read_from(ByteArrayBitInputStream.new(["bff0000000000000"].pack("H*")))
    end
    assert_invalid { LatentHyperprior.read_from(nil) }
    assert_invalid { hyperprior.write_to(nil) }
  end

  def test_latent_residual_quantization_and_validation
    latents = [0.5, 1.5, -0.5, -1.5]
    predictions = [0.0, 0.0, 0.0, 0.0]
    quantized = LatentResidualCodec.quantize_residuals(latents, predictions, 1.0)
    assert_equal [1, 2, 0, -1], quantized
    assert_equal [1.0, 2.0, 0.0, -1.0], LatentResidualCodec.reconstruct(quantized, predictions, 1.0)
    assert_equal [1, 0], LatentResidualCodec.quantize_residuals([0.5, -0.5], [0.0, 0.0], 1.0)

    assert_invalid { LatentResidualCodec.quantize_residuals([1.0], [0.0, 1.0], 1.0) }
    assert_invalid { LatentResidualCodec.quantize_residuals(nil, [0.0], 1.0) }
    assert_invalid { LatentResidualCodec.reconstruct([1], [0.0, 1.0], 1.0) }
    assert_invalid { LatentResidualCodec.reconstruct(nil, [0.0], 1.0) }
    assert_invalid { LatentResidualCodec.quantize_residuals([1.0], [0.0], 0.0) }
    assert_invalid { LatentResidualCodec.quantize_residuals([1.0], [0.0], Float::INFINITY) }
    assert_invalid { LatentResidualCodec.quantize_residuals([Float::NAN], [0.0], 1.0) }
    assert_invalid { LatentResidualCodec.quantize_residuals([Float::INFINITY], [0.0], 1.0) }
    assert_invalid { LatentResidualCodec.quantize_residuals([1e20], [0.0], 1.0) }
  end

  def test_latent_residual_codec_wire_parity
    predictions = [0.0, 0.5, -1.0, 2.0, 2.0, -0.25, 4.0, 4.0]
    latents = [0.05, 0.95, -1.02, 1.0, 3.2, -0.4, 4.0, 4.48]
    step_size = 0.1
    hyperprior = LatentHyperprior.new(2.0)
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_to(output, latents, predictions, step_size, hyperprior)
    encoded = output.to_bytes
    assert_equal "3fb999999999999a400000000000000000000008b2b55f38f4dc0000000000",
                 encoded.unpack1("H*")
    decoded = LatentResidualCodec.read_from(ByteArrayBitInputStream.new(encoded), predictions)
    assert_equal latents.length, decoded.length
    latents.each_index do |index|
      assert_operator (latents[index] - decoded[index]).abs, :<=, (step_size / 2) + 1e-9
    end

    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_with_hyperprior(output, latents, predictions, step_size, hyperprior)
    assert_equal encoded, output.to_bytes
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_to_with_hyperprior(output, latents, predictions, step_size, hyperprior)
    assert_equal encoded, output.to_bytes

    predictions2 = [0.0, 1.0, -2.0, 0.5]
    latents2 = [0.12, 0.88, -2.33, 0.49]
    model = LaplaceLatentEntropyModel.new(32, 1.5)
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_to(output, latents2, predictions2, 0.1, model)
    encoded2 = output.to_bytes
    assert_equal "3fb999999999999a00000004d20000000000", encoded2.unpack1("H*")
    decoded2 = LatentResidualCodec.read_from(ByteArrayBitInputStream.new(encoded2), predictions2, model)
    latents2.each_index do |index|
      assert_operator (latents2[index] - decoded2[index]).abs, :<=, 0.05 + 1e-9
    end
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_with_model(output, latents2, predictions2, 0.1, model)
    assert_equal encoded2, output.to_bytes

    predictions3 = [1.0, -2.0, 0.5, 10.0]
    latents3 = [1.5, -2.5, 0.0, 8.5]
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_to(output, latents3, predictions3, 0.5, LatentHyperprior.new(1.0))
    decoded3 = LatentResidualCodec.read_from(ByteArrayBitInputStream.new(output.to_bytes), predictions3)
    assert_equal latents3, decoded3
  end

  def test_latent_residual_custom_model_and_error_paths
    model = UniformModel.new(8, 1.0)
    residuals = [0, 1, -1, 3, -4, 2, -2]
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_residuals(output, residuals, model)
    encoded = output.to_bytes
    assert_equal residuals, LatentResidualCodec.read_residuals(ByteArrayBitInputStream.new(encoded), model)

    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_residuals(output, [], model)
    assert_equal [], LatentResidualCodec.read_residuals(ByteArrayBitInputStream.new(output.to_bytes), model)

    assert_invalid { LatentResidualCodec.write_residuals(ByteArrayBitOutputStream.new, [100], model) }
    [
      BadModel.new(0, 1.0),
      BadModel.new(65_537, 1.0),
      BadModel.new(4, Float::NAN),
      BadModel.new(4, Float::INFINITY),
      BadModel.new(4, -1.0)
    ].each do |bad_model|
      assert_invalid do
        LatentResidualCodec.write_residuals(ByteArrayBitOutputStream.new, [0], bad_model)
      end
    end
    assert_invalid { LatentResidualCodec.write_residuals(ByteArrayBitOutputStream.new, nil, model) }
    assert_invalid { LatentResidualCodec.write_residuals(ByteArrayBitOutputStream.new, [0], nil) }
    assert_invalid { LatentResidualCodec.read_residuals(ByteArrayBitInputStream.new("\x00" * 8), nil) }
    assert_invalid do
      LatentResidualCodec.read_residuals(
        ByteArrayBitInputStream.new(["ffffffff"].pack("H*")),
        model
      )
    end

    assert_invalid do
      LatentResidualCodec.write_to(ByteArrayBitOutputStream.new, [1.0], [0.0], 0.0, LatentHyperprior.new(1.0))
    end
    assert_invalid do
      LatentResidualCodec.write_to(ByteArrayBitOutputStream.new, [1.0], [0.0], 1.0, nil)
    end
    assert_invalid do
      LatentResidualCodec.read_from(ByteArrayBitInputStream.new("\x00" * 16), nil)
    end
    assert_invalid do
      LatentResidualCodec.read_from(ByteArrayBitInputStream.new("\x00" * 16), [0.0], nil)
    end
    assert_invalid do
      LatentResidualCodec.read_with_model(ByteArrayBitInputStream.new("\x00" * 16), [0.0], nil)
    end

    predictions = [1.0, -2.0, 0.5, 10.0]
    latents = [1.5, -2.5, 0.0, 8.5]
    output = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_to(output, latents, predictions, 0.5, LatentHyperprior.new(1.0))
    encoded = output.to_bytes
    assert_invalid do
      LatentResidualCodec.read_from(ByteArrayBitInputStream.new(encoded), [0.0, 0.0, 0.0])
    end
  end

  def test_crc32_and_ft8_known_vectors
    crc = Crc.crc32
    assert_equal 32, crc.width
    assert_equal 0x04C11DB7, crc.polynomial
    assert_equal 0xFFFFFFFF, crc.initial_value
    assert crc.reflect_input?
    assert crc.reflect_output?
    assert_equal 0xFFFFFFFF, crc.xor_out
    assert_equal 0xCBF43926, crc.compute("123456789")
    assert_equal 0, crc.compute("")
    ["", "123456789", "compression primitives", "\x00" * 257].each do |sample|
      assert_equal Zlib.crc32(sample) & 0xFFFFFFFF, crc.compute(sample)
      assert_equal crc.compute(sample), crc.compute(sample, 0, sample.bytesize)
    end
    assert_equal Zlib.crc32("compression") & 0xFFFFFFFF,
                 crc.compute("xxcompressionxx", 2, 11)
    assert_equal Zlib.crc32("compressionxx") & 0xFFFFFFFF,
                 crc.compute("xxcompressionxx", 2)
    assert_equal crc, Crc.of(32, 0x04C11DB7, 0xFFFFFFFF, true, true, 0xFFFFFFFF)
    refute_equal crc, Object.new
    assert_includes crc.inspect, "Crc("

    ft8 = Crc.ft8
    assert_equal 14, ft8.width
    assert_equal 0x2757, ft8.polynomial
    assert_equal 0, ft8.initial_value
    refute ft8.reflect_input?
    refute ft8.reflect_output?
    assert_equal 0, ft8.xor_out
    data = "\xAB\x3C".b
    assert_equal 16_178, ft8.compute(data)
    assert_equal ft8.compute(data), Crc.of(14, 0x6757, 0, false, false, 0).compute(data)
    assert_equal ft8.compute(data), ft8.compute_bits(data, 16)
    aligned = "\x12\x34\xFE\x7B".b
    assert_equal ft8.compute(aligned), ft8.compute_bits(aligned, 32)
    payload = (0...12).map { |index| (index * 37 + 11) & 0xFF }.pack("C*")
    assert_equal 3398, ft8.compute_bits(payload, 77)
    assert_equal 4811, ft8.compute_bits(payload, 82)
    assert_equal 0, ft8.compute("")
  end

  def test_crc_validation_and_range_errors
    [
      [0, 1, 0, false, false, 0],
      [33, 1, 0, false, false, 0],
      [14, -1, 0, false, false, 0],
      [14, 0x8000, 0, false, false, 0],
      [14, 0, 0, false, false, 0],
      [14, 0x6757, 0x4000, false, false, 0],
      [14, 0x6757, 0, false, false, 0x4000]
    ].each do |args|
      assert_invalid { Crc.of(*args) }
    end
    crc = Crc.ft8
    assert_invalid { crc.compute(nil) }
    assert_invalid { crc.compute(123) }
    assert_raises(IndexOutOfBoundsError) { crc.compute("\x00\x00".b, -1, 1) }
    assert_raises(IndexOutOfBoundsError) { crc.compute("\x00\x00".b, 0, -1) }
    assert_raises(IndexOutOfBoundsError) { crc.compute("\x00\x00".b, 1, 2) }
    assert_raises(IndexOutOfBoundsError) { crc.compute("\x00\x00".b, 3) }
    assert_invalid { crc.compute_bits(nil, 1) }
    assert_invalid { crc.compute_bits("\x00".b, -1) }
    assert_invalid { crc.compute_bits("\x00".b, 9) }
  end

  def test_sha256_known_vectors_ranges_and_streaming
    assert_equal 32, Sha256::DIGEST_BYTES
    assert_equal "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
                 Sha256.hex(Sha256.digest(""))
    assert_equal "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                 Sha256.hex(Sha256.digest("abc"))
    long_message = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
    assert_equal "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
                 Sha256.hex(Sha256.digest(long_message))

    [0, 55, 56, 63, 64, 65, 127, 128].each do |length|
      data = (0...length).map { |index| (index * 31 + 7) & 0xFF }.pack("C*")
      expected = Digest::SHA256.digest(data)
      assert_equal expected, Sha256.digest(data)
      assert_equal expected, Sha256.digest(data, 0, length)
      assert_equal expected, Sha256.digest_range(data, 0, length)
      assert_equal Digest::SHA256.digest(""), Sha256.digest(data, data.bytesize, 0)
    end

    input_data = "range based sha-256"
    digest = Sha256.digest(input_data)
    assert Sha256.matches(digest, Sha256.digest_range(input_data, 0, input_data.bytesize))
    assert Sha256.matches(digest, Sha256.digest(input_data, 0, input_data.bytesize))
    assert Sha256.matches(digest, Sha256.digest(input_data, 0))
    assert_equal Sha256.digest("abc"), Sha256.digest("xxabcyy", 2, 3)
    wrong = digest.dup
    wrong.setbyte(0, wrong.getbyte(0) ^ 0x01)
    refute Sha256.matches(wrong, digest)
    refute Sha256.matches("short", digest)
    assert_equal digest.unpack1("H*"), Sha256.hex(digest)

    stream_data = (0...9000).map { |index| (index * 13 + 7) & 0xFF }.pack("C*")
    assert_equal Sha256.digest(stream_data),
                 Sha256.digest_stream(ByteArrayBitInputStream.new(stream_data), stream_data.bytesize)
    assert_equal Sha256.digest(stream_data),
                 Sha256.digest(ByteArrayBitInputStream.new(stream_data), stream_data.bytesize)
    assert_equal Sha256.digest(""),
                 Sha256.digest_stream(ByteArrayBitInputStream.new(""), 0)
    assert_equal Sha256.digest(""),
                 Sha256.digest(ByteArrayBitInputStream.new(""), 0)
  end

  def test_sha256_validation_errors
    assert_invalid { Sha256.digest(nil) }
    assert_invalid { Sha256.digest(123) }
    [[-1, 1], [0, -1], [1, 2]].each do |offset, length|
      assert_raises(IndexOutOfBoundsError) { Sha256.digest_range("\x00\x00".b, offset, length) }
    end
    assert_raises(IndexOutOfBoundsError) { Sha256.digest_range("\x00\x00".b, 5, 0) }
    assert_raises(IndexOutOfBoundsError) { Sha256.digest("\x00\x00".b, 3) }
    assert_invalid { Sha256.hex(nil) }
    assert_invalid { Sha256.hex(123) }
    assert_invalid { Sha256.matches(nil, "\x00" * 32) }
    assert_invalid { Sha256.matches("\x00" * 32, nil) }
    assert_invalid { Sha256.matches(123, "\x00" * 32) }
    assert_invalid { Sha256.digest_stream(nil, 0) }
    assert_invalid { Sha256.digest_stream(ByteArrayBitInputStream.new("\x00".b), -1) }
    assert_invalid { Sha256.digest_stream(ByteArrayBitInputStream.new("\x00".b), 2) }
    assert_invalid { Sha256.digest(ByteArrayBitInputStream.new("\x00".b), 2) }
  end

  def test_chained_bit_stream_codec
    samples = [
      "".b,
      "\x2A".b,
      "\x00\x00\x00\x00".b,
      (0...257).map { |index| index % 9 == 0 ? 1 : 0 }.pack("C*"),
      (0...256).to_a.pack("C*")
    ]
    copy = CopyCodec.new
    zero = ChainedBitStreamCodec.new(copy)
    assert_equal 0, zero.stage_count
    assert_equal 0, zero.size
    assert_same copy, zero.terminal
    samples.each do |data|
      assert_equal data, decode(zero, encode(zero, data), data.bytesize)
    end

    stages = [XorTransform.new(0x5A), AddTransform.new(3)]
    chain = ChainedBitStreamCodec.new(copy, stages)
    assert_equal 2, chain.stage_count
    samples.each do |data|
      assert_equal data, decode(chain, encode(chain, data), data.bytesize)
    end

    varargs = ChainedBitStreamCodec.new(copy, XorTransform.new(0x5A), AddTransform.new(3))
    assert_equal encode(chain, "transform"), encode(varargs, "transform")
    single = ChainedBitStreamCodec.new(copy, XorTransform.new(0x11))
    assert_equal 1, single.stage_count
    assert_equal "hello".b, decode(single, encode(single, "hello"), 5)

    plain_transform = Class.new do
      def forward(output, input, hint)
        hint.times { output.write_byte(input.read_byte) }
      end

      def inverse(output, input, hint)
        forward(output, input, hint)
      end
    end.new
    duck_chain = ChainedBitStreamCodec.new(copy, plain_transform)
    assert_equal "duck".b, decode(duck_chain, encode(duck_chain, "duck"), 4)

    assert_invalid { ChainedBitStreamCodec.new(nil) }
    assert_invalid { ChainedBitStreamCodec.new(copy, nil) }
    assert_invalid { ChainedBitStreamCodec.new(copy, [XorTransform.new(1), nil]) }
    assert_invalid { ChainedBitStreamCodec.new(copy, [], XorTransform.new(1)) }
    assert_invalid { ChainedBitStreamCodec.new(copy, Object.new) }
    assert_invalid { chain.encode_to(nil, ByteArrayBitInputStream.new(""), 0) }
    assert_invalid { chain.encode_to(ByteArrayBitOutputStream.new, nil, 0) }
    assert_invalid { chain.decode_from(nil, ByteArrayBitOutputStream.new, 0) }
    assert_invalid { chain.decode_from(ByteArrayBitInputStream.new(""), nil, 0) }
  end

  def test_transform_graph_codec
    first = TransformGraphCodec::Node.new("xor-5a", XorTransform.new(0x5A))
    second = TransformGraphCodec::Node.new("xor-11", XorTransform.new(0x11))
    encoder = TransformGraphCodec.new(CopyCodec.new, [first, second])
    decoder = TransformGraphCodec.new(CopyCodec.new, [second, first])
    assert_equal TransformGraphCodec::Node, TransformNode
    assert_equal 2, encoder.node_count
    assert_equal 2, encoder.length
    samples = ["".b, "\x09".b, "\x00\x00\x00\x00\x00".b, "\x01\x02\x03\x04\x05\x01\x02\x03\x04\x05".b]
    samples.each do |data|
      encoded = encode(encoder, data)
      assert_equal data, decode(decoder, encoded, data.bytesize)
    end
    encoded = encode(encoder, "\x01\x02".b)
    expected_header = "4447504801000200010006786f722d35610006786f722d313100000001"
    assert_equal expected_header, encoded.byteslice(0, expected_header.length / 2).unpack1("H*")

    zero = TransformGraphCodec.new(CopyCodec.new, [])
    assert_equal 0, zero.node_count
    zero_encoded = encode(zero, "\x01\x02\x03\x02\x01".b)
    assert_equal "444750480100000000", zero_encoded.byteslice(0, 9).unpack1("H*")
    assert_equal "\x01\x02\x03\x02\x01".b, decode(zero, zero_encoded, 5)

    a = TransformGraphCodec::Node.new("a", XorTransform.new(1))
    b = TransformGraphCodec::Node.new("b", XorTransform.new(2))
    graph = TransformGraphCodec.new(CopyCodec.new, [a, b])
    unknown = TransformGraphCodec.new(CopyCodec.new, [a])
    encoded = encode(graph, "\x04\x04\x04\x04".b)
    assert_invalid { decode(unknown, encoded, 4) }

    bad_magic = encoded.dup
    bad_magic.setbyte(0, bad_magic.getbyte(0) ^ 1)
    assert_invalid { decode(graph, bad_magic, 4) }
    bad_version = encoded.dup
    bad_version.setbyte(4, 2)
    assert_invalid { decode(graph, bad_version, 4) }

    malformed = [
      encoded.byteslice(0, 3),
      ["44475048010000010000"].pack("H*"),
      ["44475048010000010001000000010000"].pack("H*"),
      ["44475048010002000100016100016100000001"].pack("H*"),
      ["444750480100020001000161000162000000000000000001"].pack("H*")
    ]
    malformed.each { |bytes| assert_invalid { decode(graph, bytes, 4) } }

    assert_invalid { TransformGraphCodec.new(nil, [a]) }
    assert_invalid { TransformGraphCodec.new(CopyCodec.new, nil) }
    assert_invalid { TransformGraphCodec.new(CopyCodec.new, [a, nil]) }
    assert_invalid { TransformGraphCodec.new(CopyCodec.new, [a, a]) }
    assert_invalid { TransformGraphCodec.new(CopyCodec.new, Object.new) }
    assert_invalid { TransformGraphCodec::Node.new(nil, XorTransform.new(1)) }
    assert_invalid { TransformGraphCodec::Node.new("", XorTransform.new(1)) }
    assert_invalid { TransformGraphCodec::Node.new("a", nil) }
    assert_invalid { TransformGraphCodec::Node.new("a" * 65_536, XorTransform.new(1)) }
    assert_invalid { graph.encode_to(nil, ByteArrayBitInputStream.new(""), 0) }
    assert_invalid { graph.encode_to(ByteArrayBitOutputStream.new, nil, 0) }
    assert_invalid { graph.decode_from(nil, ByteArrayBitOutputStream.new, 0) }
    assert_invalid { graph.decode_from(ByteArrayBitInputStream.new(""), nil, 0) }
  end

  def test_seekable_chunk_codec_roundtrip_and_wire
    codec = SeekableChunkCodec.new(CopyCodec.new)
    skewed = (0...129).map { |index| index % 11 == 0 ? 3 : 0 }.pack("C*")
    uniform = (0...90).to_a.pack("C*")
    ["".b, "\x4D".b, skewed, uniform].each do |data|
      [1, 7, 64, 1000].each do |chunk_size|
        container = codec.encode(data, chunk_size)
        expected_count = data.empty? ? 0 : (data.bytesize + chunk_size - 1) / chunk_size
        assert_equal expected_count, codec.chunk_count(container)
        assert_equal chunk_size, codec.chunk_size(container)
        assert_equal data.bytesize, codec.total_length(container)
        assert_equal data, codec.decode(container)
        expected_count.times do |index|
          begin_offset = index * chunk_size
          expected = data.byteslice(begin_offset, [data.bytesize - begin_offset, chunk_size].min)
          assert_equal expected, codec.decode_chunk(container, index)
        end
      end
    end

    assert_equal(
      "44434b31010000000400000003000000000000000b0000000000000000" \
      "00000000000000040000000000000008000000000000000b68656c6c6f20776f726c64",
      codec.encode("hello world", 4).unpack1("H*")
    )
    assert_equal "44434b3101000000080000000000000000000000000000000000000000",
                 codec.encode("", 8).unpack1("H*")

    hint = SeekableChunkCodec::Hint.new(3, 2)
    assert_equal hint, SeekableChunkCodec::Hint.new(3, 2)
    assert_equal hint.hash, SeekableChunkCodec::Hint.new(3, 2).hash
    assert_equal "SeekableChunkCodec.Hint{totalLength=3, chunkSize=2}", hint.to_s
    assert_invalid { SeekableChunkCodec::Hint.new(-1, 4) }
    assert_invalid { SeekableChunkCodec::Hint.new(4, 0) }
    assert_invalid { SeekableChunkCodec::Hint.new(4, -1) }
  end

  def test_seekable_chunk_codec_streaming_and_validation
    codec = SeekableChunkCodec.new(CopyCodec.new)
    data = "streamed independent chunks 0123456789".b
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(data),
                    SeekableChunkCodec::Hint.new(data.bytesize, 5))
    container = output.to_bytes
    assert_equal codec.encode(data, 5), container

    decoded = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(container), decoded, nil)
    assert_equal data, decoded.to_bytes
    decoded = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(container), decoded,
                      SeekableChunkCodec::Hint.new(data.bytesize, 5))
    assert_equal data, decoded.to_bytes
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new(container), ByteArrayBitOutputStream.new,
                        SeekableChunkCodec::Hint.new(data.bytesize, 6))
    end
    assert_invalid do
      codec.encode_to(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new(""), nil)
    end
    assert_invalid do
      codec.encode_to(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new(""),
                      SeekableChunkCodec::Hint.new(1 << 31, 4))
    end
    assert_invalid do
      codec.encode_to(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new("abc"),
                      SeekableChunkCodec::Hint.new(5, 2))
    end
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new("abc"), ByteArrayBitOutputStream.new, nil)
    end
    assert_invalid do
      codec.encode_to(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new(""),
                      "bad hint")
    end

    empty = codec.encode("", 8)
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(""), SeekableChunkCodec::Hint.new(0, 8))
    assert_equal empty, output.to_bytes
    decoded = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(empty), decoded, nil)
    assert_equal "".b, decoded.to_bytes
  end

  def test_seekable_chunk_codec_parallel_and_corruption
    codec = SeekableChunkCodec.new(CopyCodec.new)
    data = (0...300).map { |index| ((index * 31) ^ (index >> 2)) & 0xFF }.pack("C*")
    sequential = codec.encode(data, 17)
    executor = InlineExecutor.new
    parallel = codec.encode(data, 17, executor)
    assert_equal sequential, parallel
    assert_equal data, codec.decode(parallel, executor)
    assert_equal data, codec.decode(parallel)

    container = codec.encode("corruption checks", 4)
    corrupt_magic = container.dup
    corrupt_magic.setbyte(0, corrupt_magic.getbyte(0) ^ 1)
    assert_invalid { codec.decode(corrupt_magic) }
    corrupt_version = container.dup
    corrupt_version.setbyte(4, 2)
    assert_invalid { codec.decode(corrupt_version) }
    zero_chunk_size = container.dup
    zero_chunk_size.setbyte(5, 0)
    zero_chunk_size.setbyte(6, 0)
    zero_chunk_size.setbyte(7, 0)
    zero_chunk_size.setbyte(8, 0)
    assert_invalid { codec.decode(zero_chunk_size) }
    [container.byteslice(0, 3), container.byteslice(0, container.bytesize - 1),
     container + "\x00".b].each do |bad|
      assert_invalid { codec.decode(bad) }
    end
    assert_raises(IndexOutOfBoundsError) { codec.decode_chunk(container, -1) }
    assert_raises(IndexOutOfBoundsError) do
      codec.decode_chunk(container, codec.chunk_count(container))
    end

    assert_invalid { SeekableChunkCodec.new(nil) }
    assert_invalid { codec.encode(nil, 4) }
    assert_invalid { codec.encode(123, 4) }
    assert_invalid { codec.encode("", 0) }
    assert_invalid { codec.decode(nil) }
    assert_invalid { codec.decode_chunk(nil, 0) }
    assert_invalid { codec.encode(data, 4, Object.new) }
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new(container.byteslice(0, container.bytesize - 1)),
                        ByteArrayBitOutputStream.new, nil)
    end
  end
end
