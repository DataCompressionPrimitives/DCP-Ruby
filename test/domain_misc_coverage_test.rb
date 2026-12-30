# frozen_string_literal: true

require_relative "test_helper"

class DomainMiscCoverageTest < Minitest::Test
  include DCP

  LONG_MAX = (1 << 63) - 1

  class RawBits
    def initialize(values)
      @values = values
    end

    def first(count)
      @values.first(count)
    end

    def length
      @values.length
    end
  end

  class ExplodingEncodingString < String
    def encoding
      raise "boom"
    end
  end

  class HintQuery
    def allows_quality_layer?(layer)
      layer >= 0
    end
  end

  class HintCall
    def allows_quality_layer(layer)
      layer <= 1
    end
  end

  class UniformModel
    def initialize(size = 16, probability = nil)
      @size = size
      @probability = probability
    end

    def alphabet_size
      @size
    end

    def probability(_symbol)
      @probability.nil? ? 1.0 / @size : @probability
    end
  end

  class ShortInput
    def initialize(data = "ab")
      @data = data
    end

    def read_bytes(_count)
      @data
    end
  end

  class DictionaryHintStub
    attr_reader :total_length, :digest, :dictionary, :content_length

    def initialize(total_length, digest, dictionary, content_length)
      @total_length = total_length
      @digest = digest
      @dictionary = dictionary
      @content_length = content_length
    end
  end

  class DecodeDelegateStub
    def initialize(decoded)
      @decoded = decoded
    end

    def decode_from(_input, output, _hint)
      output.write_bytes(@decoded) if @decoded && !@decoded.empty?
    end

    def encode_to(_output, _input, _hint)
      nil
    end
  end

  class FakeSequence
    def initialize(length)
      @length = length
    end

    attr_reader :length
  end

  def assert_invalid
    assert_raises(InvalidArgumentError) { yield }
  end

  def bit_string_for(values_and_widths)
    values_and_widths.map { |value, width| value.to_s(2).rjust(width, "0") }.join
  end

  def graph_header(node_count, edge_count, ids: [], edges: [])
    data = "DGPH".b.dup
    data << "\x01".b
    data << [node_count].pack("n")
    data << [edge_count].pack("n")
    ids.each { |id| data << [id.bytesize].pack("n") << id.b }
    edges.each { |from, to| data << [from].pack("n") << [to].pack("n") }
    data.b
  end

  def test_dm_graphics_edge_cases
    assert_invalid { QuaternionSpline.slerp([1, 0, 0, 0], [1, 0, 0, 0], "x") }
    assert_invalid { QuaternionSpline.slerp([Float::NAN, 0, 0, 0], [1, 0, 0, 0], 0.5) }
    blended = QuaternionSpline.slerp([1.0, 0.0, 0.0, 0.0], [1.0, 0.0, 0.0, 0.0], 0.5)
    assert_in_delta 1.0, blended[0], 1e-9

    selectors = Array.new(16, 0)
    block = TextureBlockTranscoder.new(0x1234, 0x5678, selectors)
    tag_like = Object.new
    tag_like.define_singleton_method(:tag) { 1 }
    payload = block.transcode(tag_like)
    assert_equal 9, payload.bytesize
    assert_equal block, TextureBlockTranscoder.from_transcoded(payload)
    assert_equal block.hash, TextureBlockTranscoder.new(0x1234, 0x5678, Array.new(16, 0)).hash
    refute_equal block, Object.new
    assert_invalid { block.transcode(Object.new) }

    probe = SphericalHarmonicProbe.new(Array.new(9, 0.0))
    probe2 = SphericalHarmonicProbe.new(Array.new(9, 0.0))
    assert_equal Array.new(9, 0.0), probe.coefficients
    assert_equal probe, probe2
    refute_equal probe, Object.new
    assert_equal probe.hash, probe2.hash

    assert_invalid { MotionMatchingIndex.new([nil]) }
    index = MotionMatchingIndex.new([[0.0, 0.0], [1.0, 0.0]])
    match = index.find_nearest([0.1, 0.0])
    match2 = MotionMatchingIndex::Match.new(match.index, match.distance)
    assert_equal match, match2
    refute_equal match, Object.new
    assert_equal match.hash, match2.hash

    assert_invalid { GraphicsTransformSupport.checked_count(1, nil, Object.new) }
    assert_invalid { VirtualTextureMipDelta.delta(123, 456) }

    splat1 = GaussianSplatLod::Splat.new([0, 0, 0], [1, 1, 1], 0, 0.5, [0, 0])
    splat2 = GaussianSplatLod::Splat.new([0, 0, 0], [1, 1, 1], 0, 0.5, [0, 0])
    assert_equal splat1, splat2
    refute_equal splat1, Object.new
    assert_equal splat1.hash, splat2.hash

    page = MeshletClusterPage.build(0, 4, [0], [1.0, 2.0, 3.0])
    assert_equal [1.0, 2.0, 3.0], page.local_positions
    assert_invalid { SplatAttributeAtlas.from_splats([nil]) }
  end

  def test_dm_object_map_and_serde_edge_cases
    map = MapSerDe.new(Object.new, Object.new)
    assert_equal true, map.empty?
    map.put(1, "a")
    assert_equal ["a"], map.values
    assert_equal({ 1 => "a" }, map.to_h)
    enum = map.each
    assert_kind_of Enumerator, enum
    collected = []
    map.each { |key, value| collected << [key, value] }
    assert_equal [[1, "a"]], collected
    assert_match(/MapSerDe/, map.inspect)
    assert_invalid { map.write_to(nil) }

    out = MockBitOutputStream.new
    assert_invalid { ObjectSerDe.write_to(out, ExplodingEncodingString.new("abc")) }

    out = MockBitOutputStream.new
    UnsignedInteger.new(ObjectSerDe::TAG_LONG, Constants::BITS_IN_A_BYTE).write_to(out)
    BigInteger.new(1 << 63, ObjectSerDe::LONG_VALUE_BITS).write_to(out)
    assert_invalid { ObjectSerDe.read_from(MockBitInputStream.new(out.bit_string)) }

    out = MockBitOutputStream.new
    UnsignedInteger.new(ObjectSerDe::TAG_STRING, Constants::BITS_IN_A_BYTE).write_to(out)
    UnsignedInteger.new(0xFFFFFFFF, Constants::BITS_IN_AN_INT).write_to(out)
    assert_invalid { ObjectSerDe.read_from(MockBitInputStream.new(out.bit_string)) }
  end

  def test_dm_interleaving_iterator_branches
    values = [1, 2]
    next_only = Object.new
    next_only.define_singleton_method(:next) do
      raise StopIteration if values.empty?

      values.shift
    end
    iterator = InterleavingIterator.new(1, next_only)
    assert_equal [1, 2], iterator.to_a
    assert_invalid { InterleavingIterator.new(1, Object.new) }
    assert_equal true, InterleavingIterator.new(1, [1]).has_next?
    assert_equal [], InterleavingIterator.new(1, []).to_a

    lookahead = InterleavingIterator.const_get(:Lookahead).new([1])
    assert_equal true, lookahead.has_next?
    assert_equal 1, lookahead.next_item
    assert_equal false, lookahead.has_next?
    assert_raises(StopIteration) { lookahead.next_item }
  end

  def test_dm_audio_video_radio_edge_cases
    sinusoid1 = SinusoidalVocoder::Sinusoid.new(1.0, 100.0, 0.0)
    sinusoid2 = SinusoidalVocoder::Sinusoid.new(1.0, 100.0, 0.0)
    assert_equal sinusoid1, sinusoid2
    refute_equal sinusoid1, Object.new
    assert_equal sinusoid1.hash, sinusoid2.hash

    frame1 = SinusoidalVocoder::Frame.new(8000, 4, [sinusoid1])
    frame2 = SinusoidalVocoder::Frame.new(8000, 4, [sinusoid2])
    assert_equal frame1, frame2
    refute_equal frame1, Object.new
    assert_equal frame1.hash, frame2.hash

    analyzed = SinusoidalVocoder.analyze([-2, -2, -2, 2], 8000, 3)
    assert_equal 3, analyzed.sinusoids.length
    nyquist = SinusoidalVocoder.analyze([1, 0, 0, 0], 8000, 2)
    assert_equal [0.0, 4000.0], nyquist.sinusoids.map(&:frequency_hz).sort

    out = MockBitOutputStream.new
    UnsignedInteger.new(8000, 32).write_to(out)
    UnsignedInteger.new(4, 32).write_to(out)
    UnsignedInteger.new(65, 8).write_to(out)
    assert_invalid { SinusoidalVocoder.decode_from(MockBitInputStream.new(out.bit_string)) }

    frame = SemanticAudioRvq::Frame.new(2, 0, [[0, 1]])
    frame_same = SemanticAudioRvq::Frame.new(2, 0, [[0, 1]])
    assert_equal frame, frame_same
    refute_equal frame, Object.new
    assert_equal frame.hash, frame_same.hash
    assert_includes frame.inspect, "SemanticAudioRvq::Frame"

    semantic = [[0.0, 0.0]]
    scales = [[[[0.0, 0.0]], [[0.0, 0.0], [0.0, 0.0]]]]
    assert_invalid { SemanticAudioRvq.reconstruct(frame, semantic, scales, Object.new) }
    assert_equal [0.0, 0.0], SemanticAudioRvq.reconstruct(frame, semantic, scales, HintQuery.new)
    assert_equal [0.0, 0.0], SemanticAudioRvq.reconstruct(frame, semantic, scales, HintCall.new)
    short_frame = SemanticAudioRvq::Frame.new(2, 0, [[0]])
    assert_invalid { SemanticAudioRvq.reconstruct(short_frame, semantic, scales, HintQuery.new) }
    assert_invalid do
      SemanticAudioRvq.quantize_frame([1.0, 2.0], [[0.0, Float::NAN]], [])
    end

    result1 = FactorizedRvq::Result.new([0], [1.0, 2.0])
    result2 = FactorizedRvq::Result.new([0], [1.0, 2.0])
    assert_equal result1, result2
    refute_equal result1, Object.new
    assert_equal result1.hash, result2.hash
    assert_invalid { FactorizedRvq.reconstruct([0, 0], [[[1.0]], nil]) }

    grain1 = FilmGrainSideChannel.new(10, 20, 30)
    grain2 = FilmGrainSideChannel.new(10, 20, 30)
    assert_equal grain1, grain2
    refute_equal grain1, Object.new
    assert_equal grain1.hash, grain2.hash

    assert_invalid { AprsBase91.decode("z" * 10) }

    assert_invalid { XorFountainCodec::Symbol.new(1, 123) }
    symbol1 = XorFountainCodec::Symbol.new(1, "ab")
    symbol2 = XorFountainCodec::Symbol.new(1, "ab")
    assert_equal symbol1, symbol2
    refute_equal symbol1, Object.new
    assert_equal symbol1.hash, symbol2.hash
    assert_includes symbol1.inspect, "XorFountainCodec::Symbol"

    seed = (2..1000).find { |candidate| XorFountainCodec.subset_for_symbol(2, candidate).all? }
    decoder = XorFountainCodec::Decoder.new(2, 1)
    assert_equal true, decoder.add_symbol(XorFountainCodec::Symbol.new(seed, "a"))
    assert_equal [nil, nil], decoder.decode_partial

    forced = XorFountainCodec::Decoder.new(2, 1)
    forced.instance_variable_set(:@rank, 2)
    assert_raises(InvalidStateError) { forced.send(:decode_blocks) }

    hint1 = XorFountainCodec::Hint.new(2, 4, 3, 7)
    hint2 = XorFountainCodec::Hint.new(2, 4, 3, 7)
    assert_equal hint1, hint2
    refute_equal hint1, Object.new
    assert_equal hint1.hash, hint2.hash
    private_seed = XorFountainCodec.send(:random_seed, XorFountainCodec::INT32_MAX, 1, 0)
    assert_operator private_seed, :>=, XorFountainCodec::INT32_MAX
  end

  def test_dm_lossy_edge_cases
    quantized = MatryoshkaVectorQuantizer.quantize([1.0, 2.0, 3.0, 4.0], [2, 4], HintCall.new)
    assert_equal 2, quantized.length
    assert_invalid do
      MatryoshkaVectorQuantizer.quantize([1.0, 2.0], [2], Object.new)
    end

    out = ByteArrayBitOutputStream.new
    ExponentialRangeTransformer.write_to(out, [2.0, 2.0], 8)
    decoded = ExponentialRangeTransformer.read_from(ByteArrayBitInputStream.new(out.to_bytes))
    assert_equal 2, decoded.length
    assert_in_delta 2.0, decoded[0], 1e-2
    out = ByteArrayBitOutputStream.new
    ExponentialRangeTransformer.write_to(out, [4.0, 2.0, 0.5], 8)
    assert_equal 3, ExponentialRangeTransformer.read_from(ByteArrayBitInputStream.new(out.to_bytes)).length

    hll5 = HyperLogLog.new(5)
    hll5.add(1)
    assert_operator hll5.estimate, :>=, 0.0
    hll6 = HyperLogLog.new(6)
    hll6.add(1)
    assert_operator hll6.estimate, :>=, 0.0
    registers_out = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(registers_out, 4, Constants::BITS_IN_A_SHORT)
    registers_out.write_bytes("\x3f".b + ("\x00".b * 15))
    loaded = HyperLogLog.read_from(ByteArrayBitInputStream.new(registers_out.to_bytes))
    assert_kind_of Float, loaded.estimate

    out = ByteArrayBitOutputStream.new
    VectorQuantizer.write_to(out, [[0.0], [0.0]], 2, 1)
    assert_equal [[0.0], [0.0]], VectorQuantizer.read_from(ByteArrayBitInputStream.new(out.to_bytes))
    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, -1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1)
    assert_invalid { VectorQuantizer.read_from(ByteArrayBitInputStream.new(bad.to_bytes)) }
    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_double(bad, 0.0)
    BitStreamCodecSupport.write_unsigned(bad, 1, 1)
    assert_invalid { VectorQuantizer.read_from(ByteArrayBitInputStream.new(bad.to_bytes)) }

    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1 << 20)
    BitStreamCodecSupport.write_int(bad, 1 << 12)
    BitStreamCodecSupport.write_int(bad, 1)
    assert_invalid { TensorTrainPacking.unpack(ByteArrayBitInputStream.new(bad.to_bytes)) }
    cores = Array.new(4) { TensorTrainPacking::Core.new(1, 1000, 1, Array.new(1000, 0.0)) }
    assert_invalid { TensorTrainPacking.contract(cores) }
    core = TensorTrainPacking::Core.new(1, 2, 1, [1.0, 2.0])
    assert_equal 2.0, TensorTrainPacking.contract_at([core], 1)
    assert_invalid { TensorTrainPacking.contract([nil]) }

    assert_invalid { ScalarQuantizer.quantize_values(nil, 1.0) }
    assert_invalid { ScalarQuantizer.dequantize_values(nil, 1.0) }
    assert_invalid { ScalarQuantizer.dequantize_bytes(nil, 1.0) }
    assert_invalid { ScalarQuantizer.dequantize(Object.new, 1.0) }

    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_double(bad, 0.0)
    BitStreamCodecSupport.write_unsigned(bad, 1, 1)
    assert_invalid { ClusteringTransformer.read_from(ByteArrayBitInputStream.new(bad.to_bytes)) }

    nf4 = GroupWiseQuantizer.quantize([0.0, 0.0], 2, GroupWiseQuantizer::Format::NF4, 0)
    assert_equal [0.0, 0.0], GroupWiseQuantizer.dequantize(nf4)
    int4 = GroupWiseQuantizer.quantize([0.0, 4.0], 2, GroupWiseQuantizer::Format::INT4, 1)
    assert_equal 2, GroupWiseQuantizer.dequantize(int4).length

    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 2)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_doubles(bad, [0.0, 0.0])
    BitStreamCodecSupport.write_doubles(bad, [0.0])
    assert_invalid { EigenvalueSampler.read_from(ByteArrayBitInputStream.new(bad.to_bytes)) }
    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_int(bad, 2)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_doubles(bad, [0.0, 0.0])
    BitStreamCodecSupport.write_doubles(bad, [0.0, 0.0])
    BitStreamCodecSupport.write_doubles(bad, [0.0, 0.0])
    assert_invalid { EigenvalueSampler.read_from(ByteArrayBitInputStream.new(bad.to_bytes)) }

    kv_hint = KvCacheDeltaCodec::Hint.new(2, 2)
    kv = KvCacheDeltaCodec.encode([1.0, 0.0, 0.5, 0.0], kv_hint)
    assert_equal 4, KvCacheDeltaCodec.decode(kv).length
    zero_kv = KvCacheDeltaCodec.encode([0.0, 0.0, 0.0, 0.0], KvCacheDeltaCodec::Hint.new(2, 1))
    assert_equal [0.0, 0.0, 0.0, 0.0], KvCacheDeltaCodec.decode(zero_kv)

    neg_zero_min = LossyNumericSupport.java_min_f64(-0.0, -0.0)
    assert_equal true, neg_zero_min.zero? && (1.0 / neg_zero_min) == -Float::INFINITY
    pos_zero_min = LossyNumericSupport.java_min_f64(0.0, 0.0)
    assert_equal true, pos_zero_min.zero? && (1.0 / pos_zero_min) == Float::INFINITY
    pos_zero_max = LossyNumericSupport.java_max_f64(0.0, 0.0)
    assert_equal true, pos_zero_max.zero? && (1.0 / pos_zero_max) == Float::INFINITY
    neg_zero_max = LossyNumericSupport.java_max_f64(-0.0, -0.0)
    assert_equal true, neg_zero_max.zero? && (1.0 / neg_zero_max) == -Float::INFINITY
    neg_zero_f32 = LossyNumericSupport.java_max_f32(-0.0, -0.0)
    assert_equal true, neg_zero_f32.zero? && (1.0 / neg_zero_f32) == -Float::INFINITY
    assert_equal 1, LossyNumericSupport.to_signed_64(1)
    assert_equal(-(1 << 63), LossyNumericSupport.to_signed_64(1 << 63))
    assert_equal((1 << 64) - 1, LossyNumericSupport.to_unsigned_64(-1))
    assert_equal 0.0, LossyNumericSupport.bits_to_double(0)
    assert_equal true, LossyNumericSupport.negative_zero?(-0.0)
    assert_equal false, LossyNumericSupport.negative_zero?(0.0)
    assert_equal true, LossyNumericSupport.positive_zero?(0.0)
    assert_equal false, LossyNumericSupport.positive_zero?(-0.0)

    assert_equal [], DimensionalSampler.flatten([])
    assert_invalid { DimensionalSampler.flatten(nil) }
    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_int(bad, -1)
    BitStreamCodecSupport.write_int(bad, 1)
    BitStreamCodecSupport.write_doubles(bad, [])
    assert_invalid { FractalTransformer.read_from(ByteArrayBitInputStream.new(bad.to_bytes)) }
    assert_equal [5.0, 7.0],
                 PolynomialEquationQuantizer.send(:solve, [[1.0, 0.0, 5.0], [0.0, 1.0, 7.0]])
  end

  def test_dm_entropy_integrity_edge_cases
    model = UniformModel.new(16)
    assert_invalid { LatentResidualCodec.write_to(nil, [0.0], [0.0], 1.0, model) }
    out = ByteArrayBitOutputStream.new
    assert_invalid { LatentResidualCodec.write_with_hyperprior(out, [0.0], [0.0], 1.0, nil) }
    assert_invalid { LatentResidualCodec.write_with_model(out, [0.0], [0.0], 1.0, nil) }
    assert_invalid { LatentResidualCodec.read_from(nil, [0.0]) }
    assert_invalid do
      LatentResidualCodec.read_with_model(ByteArrayBitInputStream.new("\x00" * 8), [0.0], nil)
    end
    round_out = ByteArrayBitOutputStream.new
    LatentResidualCodec.write_with_model(round_out, [1.0], [0.0], 0.5, model)
    decoded = LatentResidualCodec.read_with_model(
      ByteArrayBitInputStream.new(round_out.to_bytes), [0.0], model
    )
    assert_equal [1.0], decoded
    assert_invalid { LatentResidualCodec.write_residuals(nil, [0], model) }
    assert_invalid { LatentResidualCodec.write_residuals(out, Object.new, model) }
    assert_invalid { LatentResidualCodec.write_residuals(out, [1.5], model) }
    assert_invalid { LatentResidualCodec.read_residuals(nil, model) }
    assert_invalid { LatentResidualCodec.write_residuals(out, [0], Object.new) }
    assert_invalid { LatentResidualCodec.write_residuals(out, [0], UniformModel.new(1, "x")) }
    assert_invalid do
      LatentResidualCodec.write_residuals(out, [0], UniformModel.new(2, 1.0e15))
    end
    assert_invalid { LatentResidualCodec.quantize_residuals([1.0], [0.0], "x") }
    assert_invalid { LatentResidualCodec.send(:quantize_values, ["x"], 1.0) }
    assert_equal 0, LatentResidualCodec.send(:java_round, Float::NAN)
    assert_equal LONG_MAX, LatentResidualCodec.send(:java_round, 1.0e30)
    assert_equal(-(1 << 63), LatentResidualCodec.send(:java_round, -1.0e30))

    assert_invalid { AnsFrequencyTable.normalize(FakeSequence.new(256), 4) }
    assert_invalid { AnsFrequencyTable.cumulative(FakeSequence.new(256)) }
    increment_counts = Array.new(256, 1)
    increment = AnsFrequencyTable.normalize(increment_counts, 100_000)
    assert_equal AnsFrequencyTable::TOTAL_FREQUENCY, increment.sum
    assert_equal 3841, increment[0]
    assert_equal 1, increment[1]
    decrement = AnsFrequencyTable.normalize(Array.new(256, 1), 240)
    assert_equal AnsFrequencyTable::TOTAL_FREQUENCY, decrement.sum
    assert_equal 0, AnsFrequencyTable.cumulative([0] + Array.new(255, 1))[1]

    laplace = LaplaceLatentEntropyModel.new(4, 2.0)
    assert_equal laplace.hash, LaplaceLatentEntropyModel.new(4, 2.0).hash
    assert_equal "LatentHyperprior(scale=2.0)", LatentHyperprior.new(2.0).to_s
    assert_equal(-2, ArithmeticCodingEngine::Support.trunc_div(-5, 2))

    assert_invalid { Sha256.digest_stream(Object.new, 0) }
    assert_invalid { Sha256.digest_stream(ShortInput.new, 10) }
    assert_equal Sha256.digest("ab"), Sha256.digest(ByteArrayBitInputStream.new("abc"), 0, 2)
    assert_invalid { Sha256.digest_range(123, 0, 0) }

    assert_equal Crc.crc32.hash, Crc.crc32.hash
    assert_invalid { Crc.crc32.compute_bits(123, 0) }
  end

  def test_dm_specialized_transform_and_support_edge_cases
    chunk1 = ContentDefinedChunker::Chunk.new(0, 10)
    chunk2 = ContentDefinedChunker::Chunk.new(0, 10)
    assert_equal chunk1, chunk2
    refute_equal chunk1, Object.new
    assert_equal chunk1.hash, chunk2.hash
    assert_match(/Chunk offset=0 length=10/, chunk1.inspect)

    block = Quadtree::Block.new(0, 0, 4)
    block2 = Quadtree::Block.new(0, 0, 4)
    assert_equal block, block2
    assert_equal block.hash, block2.hash
    assert_match(/Quadtree::Block x=0 y=0 size=4/, block.inspect)
    assert_invalid { Quadtree.partition(4, 4, 2, 4, 123) }
    assert_invalid { Quadtree.partition(4, 4, 2, 4) }

    event = EventCameraQuadtree::Event.new(1, 2, 3, true)
    event2 = EventCameraQuadtree::Event.new(1, 2, 3, true)
    assert_equal event, event2
    assert_equal event.hash, event2.hash
    assert_match(/EventCameraQuadtree::Event/, event.inspect)
    assert_equal(-1, EventCameraQuadtree.send(:find_block, [], 0, 0))

    assert_equal [], KeyframeDecimator.reconstruct([], [], [])
    assert_invalid { KeyframeDecimator.reconstruct([], [], [0]) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0, 1.0], [[1.0], [2.0, 3.0]], 1.0) }

    assert_invalid { PerceptualWeights.new(["x"]) }
    weights = PerceptualWeights.new([1.0, 2.0])
    assert_kind_of Enumerator, weights.each

    assert_invalid do
      IntraPredictor.predict([1, 2, 3, 4], 2, 2, 0, 0, 2, Float::NAN, 0)
    end
    assert_invalid { SymplecticIntegrator.simulate([0.0], [0.0], 1, 1.0, Object.new) }

    clipped = ColorFormatConvertor.ycbcr_to_rgb("\x00\xFF\xFF".b)
    assert_equal 0, clipped.getbyte(1)
    saturated = ColorFormatConvertor.ycbcr_to_rgb("\xFF\x00\x00".b)
    assert_equal 255, saturated.getbyte(1)
    assert_equal(-2, SpecializedSupport.trunc_div(-5, 2))
    assert_equal "AB", SpecializedSupport.binary_string([65, 66])

    assert_invalid { TransformGraphCodec.new(Object.new, Array.new(1025, nil)) }
    assert_invalid { TransformGraphCodec.new(Object.new, [Object.new]) }
    node_stub = Struct.new(:id, :transform).new("a", nil)
    assert_invalid { TransformGraphCodec.new(Object.new, [node_stub]) }
    codec = TransformGraphCodec.new(Object.new, [])
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new(graph_header(1025, 0)), ByteArrayBitOutputStream.new, 0)
    end
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new(graph_header(1, 0, ids: [""])),
                        ByteArrayBitOutputStream.new, 0)
    end
    ids = %w[a b c]
    nodes = ids.map { |id| TransformGraphCodec::Node.new(id, Object.new) }
    codec3 = TransformGraphCodec.new(Object.new, nodes)
    assert_invalid do
      codec3.decode_from(
        ByteArrayBitInputStream.new(graph_header(3, 2, ids: ids, edges: [[0, 1], [0, 2]])),
        ByteArrayBitOutputStream.new, 0
      )
    end
    assert_invalid do
      codec3.decode_from(
        ByteArrayBitInputStream.new(graph_header(3, 2, ids: ids, edges: [[0, 1], [2, 1]])),
        ByteArrayBitOutputStream.new, 0
      )
    end
    assert_invalid do
      codec3.decode_from(
        ByteArrayBitInputStream.new(graph_header(3, 2, ids: ids, edges: [[1, 2], [2, 1]])),
        ByteArrayBitOutputStream.new, 0
      )
    end
    assert_invalid { ChainedBitStreamCodec.new(Object.new, [Object.new]) }

    assert_invalid { BitStreamCodecSupport.write_unsigned(nil, 1, 8) }
    assert_invalid { BitStreamCodecSupport.read_unsigned(nil, 8) }
    assert_invalid { BitStreamCodecSupport.write_fixed_width(nil, 1, 8) }
    assert_invalid { BitStreamCodecSupport.read_fixed_width(nil, "8") }
    assert_invalid { BitStreamCodecSupport.read_fixed_width(nil, 8) }
    assert_invalid { BitStreamCodecSupport.read_fixed_width(nil, 8, 8) }
    assert_invalid { BitStreamCodecSupport.write_signed(nil, 1, 8) }
    assert_invalid { BitStreamCodecSupport.read_signed(nil, 8) }
    assert_invalid { BitStreamCodecSupport.read_bytes(nil, 1) }
    assert_invalid { BitStreamCodecSupport.write_double(nil, 1.0) }
    assert_invalid { BitStreamCodecSupport.read_double(nil) }
    assert_invalid { BitStreamCodecSupport.write_bytes(nil, "a") }
    assert_invalid { BitStreamCodecSupport.write_bytes(ByteArrayBitOutputStream.new, nil) }
  end

  def test_dm_dictionary_codec_edge_cases
    assert_invalid { DeltaCodec.write_to(nil, [1], 8) }
    assert_invalid { DeltaCodec.write_to(ByteArrayBitOutputStream.new, nil, 8) }
    assert_invalid { DeltaCodec.read_from(nil, 8) }

    big = "z" * 40
    assert_equal 1.0, DictionaryTransportSupport.dictionary_match_ratio(big, big)
    digest = Digest::SHA256.digest(big)
    header = DictionaryTransportSupport.available_dictionary_header(big)
    assert_equal true, DictionaryTransportSupport.matches_available_dictionary(header, big)
    short_header = ":#{Base64.strict_encode64('short')}:"
    assert_equal false, DictionaryTransportSupport.matches_available_dictionary(short_header, big)
    assert_equal false, DictionaryTransportSupport.matches_available_dictionary(":!:", big)
    assert_equal false, DictionaryTransportSupport.matches_available_dictionary(":A=:", big)
    assert_equal false, DictionaryTransportSupport.use_as_dictionary_matches('match="abc', "abc")

    assert_invalid { AlpCodec.write_doubles(nil, []) }
    assert_invalid { AlpCodec.write_doubles(ByteArrayBitOutputStream.new, nil) }
    assert_invalid { AlpCodec.write_floats(nil, []) }
    assert_invalid { AlpCodec.write_floats(ByteArrayBitOutputStream.new, nil) }
    assert_invalid { AlpCodec.read_doubles(nil) }
    assert_invalid { AlpCodec.read_floats(nil) }
    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad, 0xFFFFFFFF, Constants::BITS_IN_AN_INT)
    assert_invalid { AlpCodec.read_floats(ByteArrayBitInputStream.new(bad.to_bytes)) }

    doubles_out = ByteArrayBitOutputStream.new
    AlpCodec.write_doubles(doubles_out, [1.0e300])
    assert_equal [1.0e300], AlpCodec.read_doubles(ByteArrayBitInputStream.new(doubles_out.to_bytes))
    floats_out = ByteArrayBitOutputStream.new
    AlpCodec.write_floats(floats_out, [3.0e38])
    expected_float = [3.0e38].pack("g").unpack1("g")
    assert_equal [expected_float], AlpCodec.read_floats(ByteArrayBitInputStream.new(floats_out.to_bytes))
    assert_equal 0, AlpCodec.send(:java_round, Float::NAN)
    assert_equal LONG_MAX, AlpCodec.send(:java_round, Float::INFINITY)
    assert_equal(-(1 << 63), AlpCodec.send(:java_round, -Float::INFINITY))
    assert_equal LONG_MAX, AlpCodec.send(:java_round, 1.0e30)
    assert_equal(-(1 << 63), AlpCodec.send(:java_round, -1.0e30))
    assert_equal 3, AlpCodec.send(:java_round, 2.5)

    bit_string = "0" + 65.to_s(2).rjust(8, "0") + "1" + 1.to_s(2).rjust(16, "0") + "0" * 8
    assert_invalid do
      BrotliCodec.new.decode_from(
        MockBitInputStream.new(bit_string), ByteArrayBitOutputStream.new, 2
      )
    end

    assert_invalid { DictionaryCodecSupport.encode(nil, nil, nil, nil, nil) }
    assert_invalid { DictionaryCodecSupport.decode(nil, nil, nil, nil, nil) }

    prefixed = DictionaryCodecSupport::PrefixedBitInputStream.new(
      "A", MockBitInputStream.new("01010101")
    )
    bits = Array.new(9) { prefixed.read_bit.to_i }
    assert_equal "01000001", bits.first(8).join
    assert_equal 0, bits[8]

    byte_stream = DictionaryCodecSupport::PrefixedBitInputStream.new(
      "AB", MockBitInputStream.new("0" * 16)
    )
    assert_equal 0x41, byte_stream.read_byte

    partial = DictionaryCodecSupport::PrefixedBitInputStream.new(
      "AB", MockBitInputStream.new("0" * 16)
    )
    assert_equal 0, partial.read_bit.to_i
    assert_equal 130, partial.read_byte

    empty_prefix = DictionaryCodecSupport::PrefixedBitInputStream.new(
      "", ByteArrayBitInputStream.new("Z")
    )
    assert_equal 90, empty_prefix.read_byte

    bytes_stream = DictionaryCodecSupport::PrefixedBitInputStream.new(
      "AB", MockBitInputStream.new("1" * 16)
    )
    assert_equal 0, bytes_stream.read_bit.to_i
    assert_equal 3, bytes_stream.read_bytes(3).bytesize
    assert_invalid { bytes_stream.read_bytes(-1) }

    magic = "MAG".b
    digest_bytes = Digest::SHA256.digest("abc")
    decode_input = magic + digest_bytes

    short_input = ByteArrayBitInputStream.new(decode_input)
    hint = DictionaryHintStub.new(0, digest_bytes, "abcdef", 0)
    assert_invalid do
      DictionaryCodecSupport.decode(
        short_input, ByteArrayBitOutputStream.new, hint, DecodeDelegateStub.new(""), magic
      )
    end

    wrong_prefix_input = ByteArrayBitInputStream.new(decode_input)
    hint = DictionaryHintStub.new(3, digest_bytes, "abc", 0)
    assert_invalid do
      DictionaryCodecSupport.decode(
        wrong_prefix_input, ByteArrayBitOutputStream.new, hint, DecodeDelegateStub.new("xyz"), magic
      )
    end

    wrong_length_input = ByteArrayBitInputStream.new(decode_input)
    hint = DictionaryHintStub.new(4, digest_bytes, "abc", 0)
    assert_invalid do
      DictionaryCodecSupport.decode(
        wrong_length_input, ByteArrayBitOutputStream.new, hint, DecodeDelegateStub.new("abcd"), magic
      )
    end
  end

  def test_dm_remaining_branch_edges
    assert_invalid { Sha256.digest_range(nil, 0, 0) }

    small = Array.new(256, 0)
    small[0] = 1
    small[1] = 100_000
    normalized = AnsFrequencyTable.normalize(small, 100_000)
    assert_equal 1, normalized[0]
    assert_equal 4095, normalized[1]

    core1 = TensorTrainPacking::Core.new(1, 1, 2, [1.0, 0.0])
    core2 = TensorTrainPacking::Core.new(2, 1, 1, [1.0, 1.0])
    assert_equal 1.0, TensorTrainPacking.contract_at([core1, core2], [0, 0])
    assert_equal [1.0], TensorTrainPacking.contract([core1, core2])

    frame = [1, 2, 3, 4]
    assert_equal [1], IntraPredictor.predict(frame, 2, 2, 0, 1, 1, IntraPredictor::PLANAR, 0)
    assert_equal [1], IntraPredictor.predict(frame, 2, 2, 1, 0, 1, IntraPredictor::PLANAR, 0)
    assert_equal [7], IntraPredictor.predict(frame, 2, 2, 0, 0, 1, IntraPredictor::VERTICAL, 7)
    assert_equal [8], IntraPredictor.predict(frame, 2, 2, 0, 0, 1, IntraPredictor::HORIZONTAL, 8)
  end

  def test_dm_codes_remaining_edge_cases
    fsst = FsstCodec.new
    data = Random.new(7).bytes(2000)
    out = ByteArrayBitOutputStream.new
    fsst.encode_to(out, ByteArrayBitInputStream.new(data), data.bytesize)
    decoded = ByteArrayBitOutputStream.new
    fsst.decode_from(ByteArrayBitInputStream.new(out.to_bytes), decoded, data.bytesize)
    assert_equal data, decoded.to_bytes

    lzw = LzwCodec.new
    assert_invalid { lzw.send(:decode_entry, [nil] * 300, 258, 258, 0) }

    snappy = SnappyCodec.new
    payload = Random.new(42).bytes(400)
    out = ByteArrayBitOutputStream.new
    snappy.encode_to(out, ByteArrayBitInputStream.new(payload), payload.bytesize)
    decoded = ByteArrayBitOutputStream.new
    snappy.decode_from(ByteArrayBitInputStream.new(out.to_bytes), decoded, payload.bytesize)
    assert_equal payload, decoded.to_bytes

    canonical = CanonicalHuffman
    assert_invalid { canonical.build([1, 2, 3], [1, 1, 1], 1) }
    assert_invalid { canonical.send(:build_from_lengths, [1], [3], 2) }
    assert_invalid { canonical.from_code_lengths([1, 2, 3], [1, 1, 1]) }
    table = canonical.build([0, 1], [1, 1])
    assert_equal 1, table.code_length(1)
    assert_equal 2, table.symbol_count
    assert_raises(IndexOutOfBoundsError) { table.symbol_at(2) }
    assert_invalid { table.write_symbol(MockBitOutputStream.new, 9) }
    single = canonical.build([5], [1])
    assert_invalid { single.read_symbol(MockBitInputStream.new("1")) }

    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad, 0, 32)
    assert_invalid do
      CanonicalHuffmanCodec.new.decode_from(
        ByteArrayBitInputStream.new(bad.to_bytes), ByteArrayBitOutputStream.new, 1
      )
    end

    assert_invalid { CanonicalHuffmanCodec.new.encode(nil) }
    assert_invalid { CanonicalHuffmanCodec.new.encode(123) }

    range = RangeCodec.new
    round_range = range.encode("\xff" * 16)
    assert_equal ("\xff" * 16).b, range.decode(round_range, 16)

    distribution = Object.new
    distribution.define_singleton_method(:probability) { |_position, _token| "x" }
    hint = TokenArithmeticHint.new(1, 1, distribution)
    assert_invalid { TokenArithmeticCodec.new.encode("\x00", hint) }
  end
end
