# frozen_string_literal: true

require_relative "test_helper"
require "stringio"

class CoreIOCoverageTest < Minitest::Test
  include DCP

  class CoreIOCoverageChunkCopyCodec
    def encode_to(output, input, hint)
      hint.times { output.write_byte(input.read_byte) }
      nil
    end

    def decode_from(input, output, hint)
      hint.times { output.write_byte(input.read_byte) }
      nil
    end
  end

  class CoreIOCoverageShortDecodeCodec
    def encode_to(_output, _input, _hint)
      nil
    end

    def decode_from(_input, output, _hint)
      output.write_byte(0)
      nil
    end
  end

  class CoreIOCoverageBigString < String
    def bytesize
      1 << 31
    end
  end

  class CoreIOCoverageFailingFuture
    attr_reader :cancelled

    def initialize(error)
      @error = error
      @cancelled = false
    end

    def value
      raise @error
    end

    def cancel
      @cancelled = true
    end
  end

  class CoreIOCoverageNoCancelFuture
    def value
      :ok
    end
  end

  class CoreIOCoverageFailingExecutor
    def initialize(futures)
      @futures = futures.dup
    end

    def submit(&_block)
      @futures.shift
    end
  end

  class CoreIOCoverageListExecutor
    def initialize(futures)
      @futures = futures.dup
    end

    def submit(&_block)
      @futures.shift
    end
  end

  class CoreIOCoverageGetFuture
    def initialize(value)
      @value = value
    end

    def get
      @value
    end
  end

  class CoreIOCoverageResultFuture
    def initialize(value)
      @value = value
    end

    def result
      @value
    end
  end

  class CoreIOCoverageSequenceInputStream < DCP::BitInputStream
    def initialize(bits)
      super()
      @bits = bits.dup
    end

    def read_bit
      raise DCP::InvalidStateError, "No more bits." if @bits.empty?

      @bits.shift
    end
  end

  class CoreIOCoverageFlushTrackingOutputStream < DCP::BitOutputStream
    attr_reader :flushes

    def initialize
      super()
      @flushes = 0
    end

    def flush_bits
      @flushes += 1
      nil
    end
  end

  class CoreIOCoverageMarkerCodec
    include DCP::BitStreamCodec
  end

  class CoreIOCoverageMarkerTransform
    include DCP::BitStreamTransform
  end

  class CoreIOCoverageMarkerSerializable
    include DCP::BitStreamSerializable
  end

  class CoreIOCoverageMarkerEntropyModel
    include DCP::LatentEntropyModel
  end

  class CoreIOCoverageSizedEntropyModel
    include DCP::LatentEntropyModel

    def alphabet_size
      4
    end
  end

  class CoreIOCoveragePrototypeAll
    attr_reader :req, :opt, :kw, :kwreq

    def initialize(req, opt: :default_opt, kw: :default_kw, kwreq: :default_kwreq)
      @req = req
      @opt = opt
      @kw = kw
      @kwreq = kwreq
    end

    def self.read_from(input, req, opt = nil, kw: nil, kwreq:)
      [input, req, opt, kw, kwreq]
    end
  end

  class CoreIOCoveragePrototypeRequiredOnly
    attr_reader :req

    def initialize(req)
      @req = req
    end

    def self.read_from(input, req)
      [input, req]
    end
  end

  class CoreIOCoveragePrototypeMissingRequired
    def self.read_from(input, missing)
      [input, missing]
    end
  end

  class CoreIOCoveragePrototypeOptionalOnly
    def self.read_from(input, opt = nil, kw: nil)
      [input, opt, kw]
    end
  end

  class CoreIOCoveragePrototypeMissingKeyreq
    def self.read_from(input, kwreq:)
      [input, kwreq]
    end
  end

  class CoreIOCoveragePrototypeRest
    def self.read_from(input, *rest)
      [input, rest]
    end
  end

  class CoreIOCoverageClassReader
    def self.read_from(input)
      [:class_reader, input]
    end
  end

  class CoreIOCoverageBoomToF
    def to_f
      raise RangeError, "forced"
    end
  end

  def unsigned(value = 0)
    DCP::UnsignedInteger.new(value, 8)
  end

  def test_progressive_hint_validation_and_behavior
    unbounded = DCP::ProgressiveHint.new(10)
    assert_equal 10, unbounded.logical_unit_count
    assert_equal(-1, unbounded.max_bits_to_read)
    assert_equal(-1, unbounded.max_quality_layer)
    assert unbounded.frozen?
    refute unbounded.has_max_bits_to_read?
    refute unbounded.has_max_bits_to_read
    refute unbounded.has_max_quality_layer?
    refute unbounded.has_max_quality_layer
    assert unbounded.allows_quality_layer(0)
    assert unbounded.allows_quality_layer(5)
    refute unbounded.bit_limit_reached?(0)
    refute unbounded.bit_limit_reached(0)
    assert_equal(-1, unbounded.remaining_bits(0))
    assert_equal "ProgressiveHint{logicalUnitCount=10, maxBitsToRead=-1, maxQualityLayer=-1}", unbounded.to_s

    bounded = DCP::ProgressiveHint.new(20, 100, 2)
    assert bounded.has_max_bits_to_read?
    assert bounded.has_max_bits_to_read
    assert bounded.has_max_quality_layer?
    assert bounded.has_max_quality_layer
    assert bounded.allows_quality_layer(0)
    assert bounded.allows_quality_layer(2)
    refute bounded.allows_quality_layer(3)
    refute bounded.bit_limit_reached?(99)
    assert bounded.bit_limit_reached?(100)
    assert bounded.bit_limit_reached(101)
    assert_equal 70, bounded.remaining_bits(30)
    assert_equal 0, bounded.remaining_bits(100)
    assert_equal 0, bounded.remaining_bits(150)

    options_hint = DCP::ProgressiveHint.new(5, nil, nil, max_bits_to_read: 50, max_quality_layer: 1)
    assert_equal [50, 1], [options_hint.max_bits_to_read, options_hint.max_quality_layer]
    override_hint = DCP::ProgressiveHint.new(5, 10, 4, max_bits_to_read: 20)
    assert_equal [20, 4], [override_hint.max_bits_to_read, override_hint.max_quality_layer]
    option_limits = DCP::ProgressiveHint.with_limits(7, max_bits_to_read: 60, max_quality_layer: 2)
    assert_equal [7, 60, 2],
                 [option_limits.logical_unit_count, option_limits.max_bits_to_read,
                  option_limits.max_quality_layer]
    positional = DCP::ProgressiveHint.with_limits(7, 70, 3)
    assert_equal [7, 70, 3], [positional.logical_unit_count, positional.max_bits_to_read,
                              positional.max_quality_layer]

    error = assert_raises(DCP::InvalidArgumentError) { DCP::ProgressiveHint.new(1, unknown: true) }
    assert_equal "Unknown ProgressiveHint options: unknown", error.message
    assert_raises(DCP::InvalidArgumentError) { DCP::ProgressiveHint.new(-1) }
    assert_raises(DCP::InvalidArgumentError) { DCP::ProgressiveHint.new(1, -1) }
    assert_raises(DCP::InvalidArgumentError) { DCP::ProgressiveHint.new(1, nil, -1) }
    assert_raises(DCP::InvalidArgumentError) { unbounded.allows_quality_layer(-1) }
    assert_raises(DCP::InvalidArgumentError) { bounded.bit_limit_reached?(-1) }
    assert_raises(DCP::InvalidArgumentError) { bounded.remaining_bits(-1) }

    first = DCP::ProgressiveHint.new(5, 10, 2)
    same = DCP::ProgressiveHint.new(5, 10, 2)
    assert_equal first, same
    assert first.eql?(same)
    refute first == DCP::ProgressiveHint.new(5, 10, 3)
    refute first == DCP::ProgressiveHint.new(5, 11, 2)
    refute first == DCP::ProgressiveHint.new(6, 10, 2)
    refute first == Object.new
    assert_equal first.hash, same.hash
    assert_equal :value, { first => :value }[same]
  end

  def test_contract_marker_modules
    codec = CoreIOCoverageMarkerCodec.new
    assert_raises(NotImplementedError) { codec.encode_to(nil, nil, nil) }
    assert_raises(NotImplementedError) { codec.decode_from(nil, nil, nil) }

    transform = CoreIOCoverageMarkerTransform.new
    assert_raises(NotImplementedError) { transform.forward(nil, nil, nil) }
    assert_raises(NotImplementedError) { transform.inverse(nil, nil, nil) }

    assert_raises(NotImplementedError) do
      CoreIOCoverageMarkerSerializable.new.write_to(nil)
    end

    model = CoreIOCoverageMarkerEntropyModel.new
    error = assert_raises(NotImplementedError) { model.alphabet_size }
    assert_match(/alphabet_size must be implemented/, error.message)
    error = assert_raises(NotImplementedError) { model.probability(0) }
    assert_match(/probability must be implemented/, error.message)
    assert_raises(NotImplementedError) { model.length }
    assert_raises(NotImplementedError) { model.size }

    sized = CoreIOCoverageSizedEntropyModel.new
    assert_equal 4, sized.length
    assert_equal 4, sized.size
  end

  def test_specialized_support
    assert_equal 3, DCP::SpecializedSupport.trunc_div(7, 2)
    assert_equal(-3, DCP::SpecializedSupport.trunc_div(-7, 2))
    assert_equal 0, DCP::SpecializedSupport.trunc_div(-1, 2)
    assert_equal "ABC".b, DCP::SpecializedSupport.binary_string([65, 66, 67])
    assert_equal "".b, DCP::SpecializedSupport.binary_string([])
  end

  def test_prototype_support_dispatch_and_parameters
    stream = :stream
    all = CoreIOCoveragePrototypeAll.new(:req, opt: :opt, kw: :kw, kwreq: :kwreq)
    assert_equal [stream, :req, :opt, :kw, :kwreq],
                 DCP::PrototypeSupport.read_like(all, stream)

    required_only = CoreIOCoveragePrototypeRequiredOnly.new(:req)
    assert_equal [stream, :req], DCP::PrototypeSupport.read_like(required_only, stream)

    optional_only = CoreIOCoveragePrototypeOptionalOnly.new
    assert_equal [stream, nil, nil], DCP::PrototypeSupport.read_like(optional_only, stream)

    rest = CoreIOCoveragePrototypeRest.new
    assert_equal [stream, []], DCP::PrototypeSupport.read_like(rest, stream)

    singleton_prototype = Object.new
    singleton_prototype.define_singleton_method(:read_from) { |input| [:singleton, input] }
    assert_equal [:singleton, stream], DCP::PrototypeSupport.read_like(singleton_prototype, stream)

    assert_equal [:class_reader, stream],
                 DCP::PrototypeSupport.read_like(CoreIOCoverageClassReader, stream)
    assert_equal [:class_reader, stream],
                 DCP::PrototypeSupport.send(:read_from_class, CoreIOCoverageClassReader, stream)

    error = assert_raises(DCP::InvalidArgumentError) do
      DCP::PrototypeSupport.read_like(CoreIOCoveragePrototypeMissingRequired.new, stream)
    end
    assert_match(/missing reader parameter: missing/, error.message)

    error = assert_raises(DCP::InvalidArgumentError) do
      DCP::PrototypeSupport.read_like(CoreIOCoveragePrototypeMissingKeyreq.new, stream)
    end
    assert_match(/missing reader parameter: kwreq/, error.message)

    error = assert_raises(DCP::InvalidArgumentError) { DCP::PrototypeSupport.read_like(nil, stream) }
    assert_match(/must not be null/, error.message)
    error = assert_raises(DCP::InvalidArgumentError) do
      DCP::PrototypeSupport.read_like(Object.new, stream)
    end
    assert_match(/must define read_from/, error.message)
  end

  def test_array_prototype_refinements
    indexed = DCP::IndexedArray.new(unsigned(0))
    assert indexed.empty?
    indexed.put(6, unsigned(6))
    indexed.put(2, unsigned(2))
    refute indexed.empty?
    assert_equal [2, 6], indexed.keys
    assert_equal({ 2 => unsigned(2), 6 => unsigned(6) }, indexed.entries)
    assert_equal [unsigned(2), unsigned(6)], indexed.values
    expected_pairs = [[2, unsigned(2)], [6, unsigned(6)]]
    assert_instance_of Enumerator, indexed.each
    assert_equal expected_pairs, indexed.each.to_a
    yielded = []
    assert_same indexed, indexed.each { |index, value| yielded << [index, value] }
    assert_equal expected_pairs, yielded
    assert_match(/DCP::IndexedArray/, indexed.inspect)
    assert_includes indexed.inspect, "entries="
    assert_raises(DCP::InvalidArgumentError) { indexed.put("bad", unsigned(1)) }
    assert_raises(DCP::InvalidArgumentError) { indexed.put(1.5, unsigned(1)) }
    assert_raises(KeyError) { indexed[99] }

    array = DCP::ArrayPrimitive.new(unsigned(0), unsigned(1), unsigned(2), unsigned(3))
    assert_equal [1, 2, 3], array.values.map(&:value)
    copied_values = array.values
    copied_values << unsigned(9)
    assert_equal 3, array.size
    assert_instance_of Enumerator, array.each
    assert_equal [unsigned(1), unsigned(2), unsigned(3)], array.each.to_a
    yielded_values = []
    assert_same array, array.each { |value| yielded_values << value }
    assert_equal array.to_a, yielded_values
    assert_raises(DCP::InvalidArgumentError) { array[1.5] }
    assert_raises(DCP::InvalidArgumentError) { array["1"] }
    assert_raises(DCP::InvalidArgumentError) { array.write_to(nil) }
    same = DCP::ArrayPrimitive.new(unsigned(0), unsigned(1), unsigned(2), unsigned(3))
    assert array.eql?(same)
    assert_equal array.hash, same.hash
    refute_equal array.hash, DCP::ArrayPrimitive.new(unsigned(0), unsigned(9)).hash
    refute array == Object.new
    assert_equal "#<DCP::ArrayPrimitive prototype=#{unsigned(0).inspect} values=#{array.values.inspect}>",
                 array.inspect

    default = unsigned(0)
    sparse = DCP::SparseArray.new(unsigned(0), 4, default)
    sparse.set(1, unsigned(5))
    assert_instance_of Enumerator, sparse.each
    assert_equal [unsigned(0), unsigned(5), unsigned(0), unsigned(0)], sparse.each.to_a
    sparse_yielded = []
    assert_same sparse, sparse.each { |value| sparse_yielded << value }
    assert_equal sparse.to_a, sparse_yielded
    assert_raises(DCP::InvalidArgumentError) { DCP::SparseArray.new(unsigned(0), "4", unsigned(0)) }
    assert_raises(DCP::InvalidArgumentError) { sparse.write_to(nil) }
    assert_raises(DCP::InvalidArgumentError) { sparse.get("bad") }
    assert_raises(DCP::InvalidArgumentError) { sparse.set(1.5, unsigned(1)) }
    description = sparse.inspect
    assert_match(/DCP::SparseArray/, description)
    assert_includes description, "length=4"
    assert_includes description, "entries="

    assert_raises(DCP::InvalidArgumentError) do
      DCP::SparseArraySupport.write_entries(nil, {})
    end
    assert_raises(DCP::InvalidArgumentError) do
      DCP::SparseArraySupport.write_entries(DCP::MockBitOutputStream.new, nil)
    end
    assert_raises(DCP::InvalidArgumentError) do
      DCP::SparseArraySupport.read_entries(nil, unsigned(0), 10)
    end
    too_large = DCP::MockBitInputStream.new(format("%032b", 1 << 31))
    error = assert_raises(DCP::InvalidArgumentError) do
      DCP::SparseArraySupport.read_entries(too_large, unsigned(0), 10)
    end
    assert_match(/Sparse count out of range/, error.message)
    empty_input = DCP::MockBitInputStream.new(format("%032b", 0))
    assert_equal({}, DCP::SparseArraySupport.read_entries(empty_input, unsigned(0), 10))
  end

  def test_bit_stream_base_contracts
    base_input = DCP::BitInputStream.new
    error = assert_raises(NotImplementedError) { base_input.read_bit }
    assert_match(/read_bit must be implemented/, error.message)
    assert_raises(DCP::InvalidArgumentError) { base_input.read_bytes(-1) }
    assert_raises(DCP::InvalidArgumentError) { base_input.read_bits(-1) }
    assert_raises(DCP::InvalidArgumentError) { base_input.skip_bits(-1) }
    assert_instance_of Enumerator, base_input.each_bit
    assert_nil base_input.close

    sequence = CoreIOCoverageSequenceInputStream.new([DCP::Bit::TRUE, DCP::Bit::FALSE])
    seen = []
    error = assert_raises(DCP::InvalidStateError) do
      sequence.each_bit { |bit| seen << bit }
    end
    assert_equal "No more bits.", error.message
    assert_equal [DCP::Bit::TRUE, DCP::Bit::FALSE], seen

    base_output = DCP::BitOutputStream.new
    error = assert_raises(NotImplementedError) { base_output.write_bit(DCP::Bit::TRUE) }
    assert_match(/write_bit must be implemented/, error.message)
    error = assert_raises(DCP::InvalidArgumentError) { base_output.write_bytes(nil) }
    assert_match(/Data must not be nil/, error.message)
    error = assert_raises(NotImplementedError) { base_output.flush_bits }
    assert_match(/flush_bits must be implemented/, error.message)

    tracking = CoreIOCoverageFlushTrackingOutputStream.new
    assert_nil tracking.close
    assert_equal 1, tracking.flushes
  end

  def test_bit_io_implementations_remaining_paths
    assert_raises(DCP::InvalidArgumentError) { DCP::ByteArrayBitInputStream.new(nil) }
    assert_raises(DCP::InvalidArgumentError) { DCP::ByteArrayBitInputStream.new(123) }
    assert_raises(DCP::IndexOutOfBoundsError) { DCP::ByteArrayBitInputStream.new("abc", -1) }
    assert_raises(DCP::IndexOutOfBoundsError) { DCP::ByteArrayBitInputStream.new("abc", 0, -1) }

    output = DCP::ByteArrayBitOutputStream.new
    output.write_bytes("12".b)
    assert_equal 2, output.size
    assert_equal 2, output.bytesize
    assert_equal "12".b, output.to_s
    assert_equal "12".b, output.getvalue
    assert_raises(DCP::InvalidArgumentError) { output.write_bytes(nil) }
    assert_raises(DCP::InvalidArgumentError) { output.write_bytes(123) }

    mock_input = DCP::MockBitInputStream.new("10110")
    assert_equal "10110", mock_input.to_s
    assert_raises(DCP::InvalidArgumentError) { DCP::MockBitInputStream.new(nil) }

    mock_output = DCP::MockBitOutputStream.new
    mock_output.write_bits([true, false, true, false, true, false, true, false])
    assert_nil mock_output.flush_bits
    assert_equal "10101010", mock_output.bit_string

    channel_input = DCP::ChannelBitInputStream.new(StringIO.new(+"\xB3\xA5".b), 2)
    assert_equal DCP::Bit::TRUE, channel_input.read_bit
    assert_equal 0x67, channel_input.read_byte

    buffered_input = DCP::ChannelBitInputStream.new(StringIO.new(+"\x01\x02\x03\x04\x05".b), 2)
    collected = []
    collected << buffered_input.read_bytes(1)
    collected << buffered_input.read_bytes(1)
    collected << buffered_input.read_bytes(2)
    collected << buffered_input.read_bytes(1)
    assert_equal ["\x01".b, "\x02".b, "\x03\x04".b, "\x05".b], collected

    misaligned_input = DCP::ChannelBitInputStream.new(
      StringIO.new(+"\xFF\x01\x02\x03\x04\x05".b), 16
    )
    assert_equal DCP::Bit::TRUE, misaligned_input.read_bit
    assert_equal 2, misaligned_input.read_bytes(2).bytesize
    assert_raises(DCP::InvalidArgumentError) { misaligned_input.read_bytes(-1) }

    sink = StringIO.new(+"".b)
    channel_output = DCP::ChannelBitOutputStream.new(sink, 2)
    assert_nil channel_output.flush_bits
    assert_equal "", sink.string
    channel_output.write_bytes("\x01\x02\x03\x04\x05".b)
    assert_equal "\x01\x02\x03\x04".b, sink.string
    assert_equal 5, channel_output.metrics.bytes_written
    channel_output.flush_bits
    assert_equal "\x01\x02\x03\x04\x05".b, sink.string

    aligned_sink = StringIO.new(+"".b)
    aligned_output = DCP::ChannelBitOutputStream.new(aligned_sink, 2)
    aligned_output.write_byte(0x01)
    aligned_output.write_byte(0x02)
    aligned_output.write_byte(0x03)
    aligned_output.flush_bits
    assert_equal "\x01\x02\x03".b, aligned_sink.string

    mixed_sink = StringIO.new(+"".b)
    mixed_output = DCP::ChannelBitOutputStream.new(mixed_sink, 16)
    mixed_output.write_bit(DCP::Bit::TRUE)
    mixed_output.write_byte(0xA5)
    mixed_output.write_bytes("\x01\x02".b)
    mixed_output.write_bits([DCP::Bit::FALSE, DCP::Bit::TRUE])
    mixed_output.flush_bits
    assert_equal 27, mixed_output.metrics.bits_written
    assert_operator mixed_sink.string.bytesize, :>, 0
  end

  def test_seekable_chunk_codec_validation_paths
    codec = DCP::SeekableChunkCodec.new(CoreIOCoverageChunkCopyCodec.new)
    hint = DCP::SeekableChunkCodec::Hint.new(3, 2)

    assert_raises(DCP::InvalidArgumentError) do
      codec.encode_to(nil, DCP::ByteArrayBitInputStream.new("abc"), hint)
    end
    assert_raises(DCP::InvalidArgumentError) do
      codec.encode_to(DCP::ByteArrayBitOutputStream.new, nil, hint)
    end
    assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(nil, DCP::ByteArrayBitOutputStream.new, nil)
    end
    assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(""), nil, nil)
    end
    assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(""), DCP::ByteArrayBitOutputStream.new, "bad")
    end
    assert_raises(DCP::InvalidArgumentError) { codec.decode(123) }
    assert_raises(DCP::InvalidArgumentError) { codec.decode_chunk(123, 0) }

    container = codec.encode("abcdef", 2)

    negative_chunk_size_header =
      DCP::SeekableChunkCodec::MAGIC + [DCP::SeekableChunkCodec::VERSION].pack("C") +
      [0x80000000].pack("L>") + [0].pack("l>") + [0].pack("q>")
    assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(negative_chunk_size_header),
                        DCP::ByteArrayBitOutputStream.new, nil)
    end

    negative_total_header =
      DCP::SeekableChunkCodec::MAGIC + [DCP::SeekableChunkCodec::VERSION].pack("C") +
      [4].pack("l>") + [0].pack("l>") + [0x8000000000000000].pack("Q>")
    assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(negative_total_header),
                        DCP::ByteArrayBitOutputStream.new, nil)
    end

    bad_version = container.dup
    bad_version.setbyte(4, 2)
    assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(bad_version),
                        DCP::ByteArrayBitOutputStream.new, nil)
    end

    bad_count = container.dup
    bad_count[9, 4] = [0].pack("l>")
    error = assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(bad_count),
                        DCP::ByteArrayBitOutputStream.new, nil)
    end
    assert_match(/chunk count does not match/, error.message)

    truncated_offsets = container.byteslice(0, 29)
    error = assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(truncated_offsets),
                        DCP::ByteArrayBitOutputStream.new, nil)
    end
    assert_match(/Truncated seekable chunk offset table/, error.message)

    truncated_payload = container.byteslice(0, container.bytesize - 1)
    error = assert_raises(DCP::InvalidArgumentError) do
      codec.decode_from(DCP::ByteArrayBitInputStream.new(truncated_payload),
                        DCP::ByteArrayBitOutputStream.new, nil)
    end
    assert_match(/Truncated seekable chunk container/, error.message)

    fake_data = CoreIOCoverageBigString.new("x")
    error = assert_raises(DCP::InvalidArgumentError) { codec.encode(fake_data, 4) }
    assert_match(/exceeds array limit/, error.message)

    huge_total_header = DCP::SeekableChunkCodec::MAGIC + [DCP::SeekableChunkCodec::VERSION].pack("C") +
                         [1 << 30].pack("l>") + [2].pack("l>") + [1 << 31].pack("q>") +
                         [0, 0, 0].pack("q>*")
    error = assert_raises(DCP::InvalidArgumentError) { codec.decode(huge_total_header) }
    assert_match(/decode length exceeds array limit/, error.message)

    layout = DCP::SeekableChunkCodec::Layout.new(
      chunk_size: 2, chunk_count: 1, total_length: 2, payload_start: 0, offsets: [-1, 1]
    )
    assert_raises(DCP::InvalidArgumentError) do
      codec.send(:decode_chunk_from_layout, container, layout, 0)
    end

    assert_raises(DCP::InvalidArgumentError) { codec.send(:decode_chunk_bytes, "abc", -1, 1, 1) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:decode_chunk_bytes, "abc", 3, 1, 1) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:decode_chunk_bytes, "abc", 0, -1, 1) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:decode_chunk_bytes, "abc", 2, 2, 1) }
    error = assert_raises(DCP::InvalidArgumentError) do
      codec.send(:decode_chunk_bytes, "".b, 0, 0, 1)
    end
    assert_match(/Truncated seekable chunk payload/, error.message)

    short_codec = DCP::SeekableChunkCodec.new(CoreIOCoverageShortDecodeCodec.new)
    error = assert_raises(DCP::InvalidArgumentError) do
      short_codec.send(:decode_chunk_bytes, "\x00\x00".b, 0, 2, 2)
    end
    assert_match(/raw length mismatch/, error.message)

    mismatch_count = DCP::SeekableChunkCodec::MAGIC + [DCP::SeekableChunkCodec::VERSION].pack("C") +
                     [2].pack("l>") + [0].pack("l>") + [6].pack("q>")
    error = assert_raises(DCP::InvalidArgumentError) { codec.decode(mismatch_count) }
    assert_match(/chunk count does not match/, error.message)

    missing_table = DCP::SeekableChunkCodec::MAGIC + [DCP::SeekableChunkCodec::VERSION].pack("C") +
                    [2].pack("l>") + [3].pack("l>") + [6].pack("q>")
    error = assert_raises(DCP::InvalidArgumentError) { codec.decode(missing_table) }
    assert_match(/Truncated seekable chunk offset table/, error.message)

    assert_raises(DCP::InvalidArgumentError) { codec.send(:validate_header, 0, 0, 0) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:validate_header, 4, -1, 0) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:validate_header, 4, 0, -1) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:validate_offsets, []) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:validate_offsets, [1, 2]) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:validate_offsets, [0, 5, 3]) }
    assert_raises(DCP::InvalidArgumentError) do
      codec.send(:validate_offsets, [0, (1 << 31)])
    end
    assert_raises(DCP::InvalidArgumentError) { codec.send(:chunk_count_for, 4, 0) }
    assert_raises(DCP::InvalidArgumentError) { codec.send(:chunk_count_for, 1 << 31, 1) }
    assert_raises(DCP::InvalidArgumentError) do
      codec.send(:build_container, 0, 1, 0, [CoreIOCoverageBigString.new("x")])
    end
  end

  def test_seekable_chunk_executor_paths
    codec = DCP::SeekableChunkCodec.new(CoreIOCoverageChunkCopyCodec.new)

    get_future = CoreIOCoverageGetFuture.new("from_get")
    result_future = CoreIOCoverageResultFuture.new("from_result")
    executor = CoreIOCoverageListExecutor.new([get_future, result_future, "plain"])
    assert_equal %w[from_get from_result plain],
                 codec.send(:execute_chunks, executor, 3) { |index| index }
    assert_equal [0, 1, 2], codec.send(:execute_chunks, nil, 3) { |index| index }

    failing_future = CoreIOCoverageFailingFuture.new(RuntimeError.new("executor failure"))
    no_cancel_future = CoreIOCoverageNoCancelFuture.new
    failing_executor = CoreIOCoverageFailingExecutor.new([failing_future, no_cancel_future])
    error = assert_raises(RuntimeError) do
      codec.send(:execute_chunks, failing_executor, 2) { |index| index }
    end
    assert_equal "executor failure", error.message
    assert failing_future.cancelled

    assert_raises(DCP::InvalidArgumentError) do
      codec.send(:execute_chunks, Object.new, 1) { |index| index }
    end
  end

  def test_zig_zag_iterator_state_methods
    iterator = DCP::ZigZagIterator.new(3)
    assert iterator.has_next?
    assert_equal 0, iterator.next_item
    assert_equal(-1, iterator.next)
    assert_equal 1, iterator.next_item
    refute iterator.has_next?
    error = assert_raises(StopIteration) { iterator.next_item }
    assert_match(/exhausted/, error.message)
    empty = DCP::ZigZagIterator.new(0)
    refute empty.has_next?
    assert_raises(DCP::InvalidArgumentError) { DCP::ZigZagIterator.new("3") }
  end

  def test_lossy_numeric_support_branches
    support = DCP::LossyNumericSupport

    assert_equal 1.5, support.to_f32(1.5)
    assert support.to_f32(Float::NAN).nan?
    assert_equal Float::INFINITY, support.to_f32(Float::INFINITY)
    assert_equal(-Float::INFINITY, support.to_f32(-Float::INFINITY))
    with_forced_float_pack_range_error do
      assert_equal(-Float::INFINITY, support.to_f32(-1.0))
      assert_equal Float::INFINITY, support.to_f32(1.0)
    end

    assert_equal 0, support.java_round_double(Float::NAN)
    assert_equal DCP::LossyNumericSupport::LONG_MAX,
                 support.java_round_double(DCP::LossyNumericSupport::LONG_MAX_AS_DOUBLE)
    assert_equal DCP::LossyNumericSupport::LONG_MIN,
                 support.java_round_double(-DCP::LossyNumericSupport::LONG_MAX_AS_DOUBLE)
    assert_equal 2, support.java_round_double(1.5)
    assert_equal 1, support.java_round_double(1.4)
    assert_equal(-1, support.java_round_double(-1.5))

    assert_equal 0, support.java_round_float(Float::NAN)
    assert_equal DCP::LossyNumericSupport::INT_MAX,
                 support.java_round_float(DCP::LossyNumericSupport::INT_MAX_AS_FLOAT)
    assert_equal DCP::LossyNumericSupport::INT_MIN,
                 support.java_round_float(-DCP::LossyNumericSupport::INT_MAX_AS_FLOAT)
    assert_equal 2, support.java_round_float(1.5)
    assert_equal 1, support.java_round_float(1.4)

    assert support.java_min_f64(Float::NAN, 1.0).nan?
    assert support.java_min_f64(1.0, Float::NAN).nan?
    min_negative_zero = support.java_min_f64(-0.0, 0.0)
    assert_equal 0.0, min_negative_zero
    assert_equal(-Float::INFINITY, 1.0 / min_negative_zero)
    min_positive_zero = support.java_min_f64(0.0, 0.0)
    assert_equal 0.0, min_positive_zero
    assert_equal Float::INFINITY, 1.0 / min_positive_zero
    assert_equal 1.0, support.java_min_f64(1.0, 2.0)
    assert_equal 2.0, support.java_min_f64(3.0, 2.0)

    assert support.java_max_f64(Float::NAN, 1.0).nan?
    assert support.java_max_f64(1.0, Float::NAN).nan?
    max_positive_zero = support.java_max_f64(0.0, -0.0)
    assert_equal 0.0, max_positive_zero
    assert_equal Float::INFINITY, 1.0 / max_positive_zero
    max_negative_zero = support.java_max_f64(-0.0, -0.0)
    assert_equal 0.0, max_negative_zero
    assert_equal(-Float::INFINITY, 1.0 / max_negative_zero)
    assert_equal 2.0, support.java_max_f64(2.0, 1.0)
    assert_equal 2.0, support.java_max_f64(1.0, 2.0)

    assert support.java_max_f32(Float::NAN, 1.0).nan?
    assert support.java_max_f32(1.0, Float::NAN).nan?
    max32_positive_zero = support.java_max_f32(0.0, -0.0)
    assert_equal 0.0, max32_positive_zero
    assert_equal Float::INFINITY, 1.0 / max32_positive_zero
    max32_negative_zero = support.java_max_f32(-0.0, -0.0)
    assert_equal 0.0, max32_negative_zero
    assert_equal(-Float::INFINITY, 1.0 / max32_negative_zero)
    assert_equal 2.0, support.java_max_f32(1.0, 2.0)
    assert_equal 2.0, support.java_max_f32(2.0, 1.0)

    assert_equal 1.0, support.java_exp(0.0)
    assert_equal Float::INFINITY, support.java_exp(CoreIOCoverageBoomToF.new)
    assert_equal 8.0, support.java_pow(2, 3)
    assert_equal Float::INFINITY, support.java_pow(CoreIOCoverageBoomToF.new, 2)

    assert_equal 1, support.to_int32(1)
    assert_equal(-1, support.to_int32(0xFFFFFFFF))
    assert_equal(-(1 << 31), support.to_int32(1 << 31))
    assert_equal 5, support.to_signed_64(5)
    assert_equal(-1, support.to_signed_64(0xFFFFFFFFFFFFFFFF))
    assert_equal(-(1 << 63), support.to_signed_64(1 << 63))
    assert_equal((1 << 63) - 1, support.to_signed_64((1 << 63) - 1))
    assert_equal 0xFFFFFFFFFFFFFFFF, support.to_unsigned_64(-1)

    double_bits = support.double_raw_bits(1.5)
    assert_equal 1.5, support.bits_to_double(double_bits)
    assert_equal(-2.5, support.bits_to_double(support.double_raw_bits(-2.5)))
    assert_equal 0x3FC00000, support.float_raw_bits(1.5)
    assert_equal(0xBFC00000 - (1 << 32), support.float_raw_bits(-1.5))
    with_forced_float_pack_range_error do
      assert_equal(-0x80000000, support.float_raw_bits(-1.0))
      assert_equal 0x7F800000, support.float_raw_bits(1.0)
    end

    assert support.negative_zero?(-0.0)
    refute support.negative_zero?(0.0)
    refute support.negative_zero?(1.0)
    assert support.positive_zero?(0.0)
    refute support.positive_zero?(-0.0)
    refute support.positive_zero?(1.0)
  end

  private

  def with_forced_float_pack_range_error
    original = Array.instance_method(:pack)
    verbose = $VERBOSE
    begin
      $VERBOSE = nil
      Array.send(:define_method, :pack) do |format, *args, **kwargs|
        raise RangeError, "forced float pack failure" if format == "g"

        original.bind_call(self, format, *args, **kwargs)
      end
    ensure
      $VERBOSE = verbose
    end
    yield
  ensure
    if original
      verbose = $VERBOSE
      begin
        $VERBOSE = nil
        Array.send(:define_method, :pack, original)
      ensure
        $VERBOSE = verbose
      end
    end
  end
end
