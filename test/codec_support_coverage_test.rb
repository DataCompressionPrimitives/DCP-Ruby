# frozen_string_literal: true

require_relative "test_helper"

class CodecSupportCoverageTest < Minitest::Test
  include DCP

  class RowDistribution
    def initialize(rows)
      @rows = rows
    end

    def probability(position, token)
      @rows[position][token]
    end
  end

  class StubDelegate
    def initialize(decoded = "".b)
      @decoded = decoded
    end

    def encode_to(_output, _input, _length); end

    def decode_from(_input, output, _length)
      output.write_bytes(@decoded)
    end
  end

  class EmptyReadInput
    def read_bytes(_count)
      "".b
    end
  end

  class SimpleOutput
    attr_reader :bytes

    def initialize
      @bytes = String.new(encoding: Encoding::BINARY)
    end

    def write_byte(value)
      @bytes << (value & 0xFF)
    end

    def write_bytes(data)
      @bytes << data
    end
  end

  class OverBitInput < DCP::BitInputStream
    def initialize(bytes)
      super()
      @inner = DCP::ByteArrayBitInputStream.new(bytes)
    end

    def read_byte
      @inner.read_byte
    end

    def read_bytes(count)
      @inner.read_bytes(count)
    end

    def read_bit
      fake = Object.new
      fake.define_singleton_method(:to_i) { 2 }
      fake
    end
  end

  class SwitchingBitInput < DCP::BitInputStream
    def initialize(bytes, normal_count, fake_to_i)
      super()
      @inner = DCP::ByteArrayBitInputStream.new(bytes)
      @normal_count = normal_count
      @fake_to_i = fake_to_i
      @index = 0
    end

    def read_byte
      @inner.read_byte
    end

    def read_bytes(count)
      @inner.read_bytes(count)
    end

    def read_bit
      if @index < @normal_count
        @index += 1
        return DCP::Bit::FALSE
      end
      @index += 1
      value = @fake_to_i
      fake = Object.new
      fake.define_singleton_method(:to_i) { value }
      fake
    end
  end

  def out_stream
    ByteArrayBitOutputStream.new
  end

  def encode(codec, data, hint = data.bytesize)
    output = out_stream
    codec.encode_to(output, ByteArrayBitInputStream.new(data), hint)
    output.to_bytes
  end

  def decode(codec, data, hint)
    output = out_stream
    codec.decode_from(ByteArrayBitInputStream.new(data), output, hint)
    output.to_bytes
  end

  def roundtrip(codec, data, hint = data.bytesize)
    decode(codec, encode(codec, data, hint), hint)
  end

  def assert_invalid(pattern = nil)
    error = assert_raises(InvalidArgumentError) { yield }
    assert_match(pattern, error.message) if pattern
    error
  end

  def with_constant(klass, name, value)
    old = klass.const_get(name, false)
    klass.send(:remove_const, name)
    klass.const_set(name, value)
    yield
  ensure
    klass.send(:remove_const, name) if klass.const_defined?(name, false)
    klass.const_set(name, old)
  end

  def with_fake_decoder(value)
    engine = DCP::ArithmeticCodingEngine
    original = engine.const_get(:Decoder, false)
    engine.send(:remove_const, :Decoder)
    fake = Class.new do
      define_method(:initialize) { |_input| nil }
      define_method(:value) { |_total| value }
      define_method(:update) { |*_arguments| nil }
    end
    engine.const_set(:Decoder, fake)
    yield
  ensure
    engine.send(:remove_const, :Decoder) if engine.const_defined?(:Decoder, false)
    engine.const_set(:Decoder, original)
  end

  def bits_of(bytes)
    bytes.unpack("B*").first
  end

  def test_dictionary_codec_support_prefixed_input_stream
    prefixed = DictionaryCodecSupport::PrefixedBitInputStream
    stream = prefixed.new("\xAB".b, ByteArrayBitInputStream.new("\xCD".b))
    bits = 8.times.map { stream.read_bit.to_i }.join
    assert_equal format("%08b", 0xAB), bits
    assert_equal 0xCD, stream.read_byte

    byte_reader = prefixed.new("\xAA\xBB".b, ByteArrayBitInputStream.new("\xCC\xDD".b))
    assert_equal 0xAA, byte_reader.read_byte
    assert_equal 0xBB, byte_reader.read_byte
    assert_equal 0xCC, byte_reader.read_byte

    aligned = prefixed.new("\xAA\xBB".b, ByteArrayBitInputStream.new("\xCC\xDD".b))
    assert_equal "\xAA\xBB".b, aligned.read_bytes(2)
    assert_equal 0xCC, aligned.read_byte

    aligned_long = prefixed.new("\xAA\xBB".b, ByteArrayBitInputStream.new("\xCC\xDD".b))
    assert_equal "\xAA\xBB\xCC".b, aligned_long.read_bytes(3)
    assert_raises(InvalidArgumentError) { aligned_long.read_bytes(-1) }

    unaligned = prefixed.new("\xAA\xBB".b, ByteArrayBitInputStream.new("\xCC\xDD".b))
    unaligned.read_bit
    combined_bits = bits_of("\xAA\xBB".b) + bits_of("\xCC\xDD".b)
    expected_bits = combined_bits[1, 24]
    assert_equal expected_bits, bits_of(unaligned.read_bytes(3))
  end

  def test_dictionary_codec_support_encode_decode_validation_and_errors
    support = DictionaryCodecSupport
    hint = SharedDictionaryHint.new("dict".b, 2)
    delegate = StubDelegate.new
    magic = "MAGIC".b
    output = out_stream
    input = ByteArrayBitInputStream.new("payload".b)

    assert_invalid(/Output and input streams must not be null/) do
      support.encode(nil, input, hint, delegate, magic)
    end
    assert_invalid(/Output and input streams must not be null/) do
      support.encode(output, nil, hint, delegate, magic)
    end
    assert_invalid(/Input and output streams must not be null/) do
      support.decode(nil, output, hint, delegate, magic)
    end
    assert_invalid(/Input and output streams must not be null/) do
      support.decode(input, nil, hint, delegate, magic)
    end

    assert_equal false, support.send(:secure_equal?, "a".b, "bb".b)
    assert_equal true, support.send(:secure_equal?, "abc".b, "abc".b)
    assert_equal false, support.send(:secure_equal?, "abc".b, "abd".b)

    header = magic + hint.digest
    truncated_hint = SharedDictionaryHint.new("dict".b, 0)
    truncated_delegate = StubDelegate.new("di".b)
    assert_invalid(/decoded prefix is truncated/) do
      support.decode(
        ByteArrayBitInputStream.new(header + "x".b), out_stream, truncated_hint,
        truncated_delegate, magic
      )
    end

    mismatch_delegate = StubDelegate.new("xxxx".b)
    assert_invalid(/decoded prefix does not match/) do
      support.decode(
        ByteArrayBitInputStream.new(header + "x".b), out_stream, truncated_hint,
        mismatch_delegate, magic
      )
    end

    length_delegate = StubDelegate.new("dictabc".b)
    assert_invalid(/content length mismatch/) do
      support.decode(
        ByteArrayBitInputStream.new(header + "x".b), out_stream, hint,
        length_delegate, magic
      )
    end

    empty_hint = SharedDictionaryHint.new("dict".b, 0)
    empty_delegate = StubDelegate.new("dict".b)
    empty_output = out_stream
    support.decode(
      ByteArrayBitInputStream.new(header + "x".b), empty_output, empty_hint,
      empty_delegate, magic
    )
    assert_equal "".b, empty_output.to_bytes

    content_delegate = StubDelegate.new("dicthello".b)
    content_output = out_stream
    content_hint = SharedDictionaryHint.new("dict".b, 5)
    support.decode(
      ByteArrayBitInputStream.new(header + "x".b), content_output, content_hint,
      content_delegate, magic
    )
    assert_equal "hello".b, content_output.to_bytes
  end

  def test_shared_dictionary_hint_validation_equality_and_inspect
    assert_invalid(/Dictionary must be a String/) { SharedDictionaryHint.new(123, 1) }
    assert_invalid(/Content length must be an integer/) do
      SharedDictionaryHint.new("d".b, "1")
    end
    assert_invalid(/exceeds signed 64-bit range/) do
      SharedDictionaryHint.new("d".b, 1 << 63)
    end

    first = SharedDictionaryHint.new("dict".b, 10)
    second = SharedDictionaryHint.new("dict".b, 10)
    third = SharedDictionaryHint.new("dict".b, 11)
    assert_equal first, second
    refute first == third
    refute first == Object.new
    assert_equal first.hash, second.hash
    assert_match(/content_length=10 dictionary_bytes=4/, first.inspect)

    max_hint = SharedDictionaryHint.new("d".b, (1 << 63) - 1)
    assert_invalid(/total length out of range/) { max_hint.total_length }
  end

  def test_fsst_escape_paths_roundtrip
    codec = FsstCodec.new
    state = 12_345
    data = Array.new(512) do
      state = (state * 1_103_515_245 + 12_345) & 0x7FFFFFFF
      (state >> 16) & 0xFF
    end.pack("C*")
    encoded = encode(codec, data)
    assert_equal data, decode(codec, encoded, data.bytesize)
    assert_equal data, roundtrip(codec, data)
    assert_equal "".b, roundtrip(codec, "".b)
  end

def test_canonical_huffman_codec_and_core_table_errors
  codec = CanonicalHuffmanCodec.new
  zero_count = [0].pack("N")
  assert_invalid(/symbol count out of range/) { decode(codec, zero_count, 1) }

  assert_invalid(/code length out of range/) do
    CanonicalHuffman.build([1, 2, 3], [1, 1, 1], 1)
  end
  assert_invalid(/code length out of range/) do
    CanonicalHuffman.send(:build_from_lengths, [1], [0], 62)
  end
  assert_invalid(/duplicate codes/) do
    CanonicalHuffman.send(:build_from_lengths, [1, 2], [2, 1], 62)
  end
  assert_invalid(/prefix conflict/) do
    CanonicalHuffman.send(:build_from_lengths, [1, 2, 3], [1, 1, 62], 62)
  end
  CanonicalHuffman.send(:assign_lengths, nil, 0, [], {})
  leaf = CanonicalHuffman::Node.new
  leaf.symbol = 8
  tree_node = CanonicalHuffman::TreeNode.new(1, 8, leaf, nil, nil)
  assert_raises(InvalidStateError) do
    CanonicalHuffman.send(:assign_lengths, tree_node, 0, [], {})
  end
end

def test_token_arithmetic_invalid_probability_branch
  codec = TokenArithmeticCodec.new
  row = Array.new(256, 0.0)
  row["a".ord] = "bad"
  distribution = RowDistribution.new([row])
  hint = TokenArithmeticHint.new(1, 256, distribution)
  assert_invalid(/Invalid token probability/) do
    codec.encode("a".b, hint)
  end
end

  def test_variable_name_codec_decode_limits_and_encode_limits
    codec = VariableNameCodec.new
    definition_overflow = [1, 0, 5].pack("C*")
    assert_invalid(/Name definition exceeds/) do
      decode(codec, definition_overflow, 2)
    end

    reference_overflow = [1, 0, 3, 97, 98, 99, 2, 0, 0].pack("C*")
    assert_invalid(/Name reference exceeds/) do
      decode(codec, reference_overflow, 4)
    end

    with_constant(VariableNameCodec, :MAXIMUM_NAMES, 2) do
      assert_invalid(/Too many variable names/) do
        codec.send(:encode_records, out_stream, "a b c d".b)
      end
    end

    with_constant(VariableNameCodec, :MAXIMUM_NAMES, 1) do
      assert_invalid(/Variable name too long/) do
        codec.send(:encode_records, out_stream, "aa".b)
      end
    end
  end

  def test_morse_decode_errors
    codec = MorseCodec.new
    unknown = out_stream
    7.times { BitStreamCodecSupport.write_unsigned(unknown, MorseCodec::DOT, 2) }
    BitStreamCodecSupport.write_unsigned(unknown, MorseCodec::END_TOKEN, 2)
    assert_invalid(/Unknown Morse code/) { decode(codec, unknown.to_bytes, 1) }

    word = out_stream
    BitStreamCodecSupport.write_unsigned(word, MorseCodec::DOT, 2)
    BitStreamCodecSupport.write_unsigned(word, MorseCodec::WORD_SPACE, 2)
    assert_invalid(/Word space inside Morse character/) { decode(codec, word.to_bytes, 1) }
  end

  def test_lz77_match_helpers_and_input_type
    match = Lz77MatchFinder::Match.new(3, 5)
    assert_equal [3, 5], match.to_a
    assert_equal match.hash, Lz77MatchFinder::Match.new(3, 5).hash
    assert_equal "#<DCP::Lz77MatchFinder::Match length=3 distance=5>", match.inspect
    refute match == Lz77MatchFinder::Match.new(4, 5)
    assert_invalid(/Input must be a String/) do
      Lz77MatchFinder.new(123, 64, 3, 32)
    end
  end

  def test_smaz_decode_entry_overflow
    codec = SmazCodec.new
    assert_invalid(/Smaz dictionary entry exceeds/) do
      decode(codec, [0].pack("C"), 2)
    end
  end

  def test_frame_of_reference_edge_cases
    for_int = out_stream
    assert_invalid(/Output and values must not be null/) do
      FrameOfReference.write_ints(nil, [1], 4)
    end
    assert_invalid(/Output and values must not be null/) do
      FrameOfReference.write_ints(for_int, nil, 4)
    end
    assert_invalid(/Input must not be null/) { FrameOfReference.read_ints(nil) }

    equal_ints = out_stream
    FrameOfReference.write_ints(equal_ints, [5, 5], 4)
    assert_equal [5, 5],
                 FrameOfReference.read_ints(ByteArrayBitInputStream.new(equal_ints.to_bytes))

    varied_ints = out_stream
    FrameOfReference.write_ints(varied_ints, [5, 3, 10, 2], 4)
    assert_equal [5, 3, 10, 2],
                 FrameOfReference.read_ints(ByteArrayBitInputStream.new(varied_ints.to_bytes))

    assert_invalid(/Output and values must not be null/) do
      FrameOfReference.write_longs(nil, [1], 4)
    end
    assert_invalid(/Output and values must not be null/) do
      FrameOfReference.write_longs(out_stream, nil, 4)
    end
    assert_invalid(/Long value out of 64-bit range/) do
      FrameOfReference.write_longs(out_stream, [1 << 63], 4)
    end
    assert_invalid(/Input must not be null/) { FrameOfReference.read_longs(nil) }

    empty_longs = out_stream
    FrameOfReference.write_longs(empty_longs, [], 4)
    assert_equal [],
                 FrameOfReference.read_longs(ByteArrayBitInputStream.new(empty_longs.to_bytes))

    equal_longs = out_stream
    FrameOfReference.write_longs(equal_longs, [7, 7], 2)
    assert_equal [7, 7],
                 FrameOfReference.read_longs(ByteArrayBitInputStream.new(equal_longs.to_bytes))

    varied_longs = out_stream
    FrameOfReference.write_longs(varied_longs, [5, 3, 10, 2], 4)
    assert_equal [5, 3, 10, 2],
                 FrameOfReference.read_longs(ByteArrayBitInputStream.new(varied_longs.to_bytes))

    bad_header = out_stream
    BitStreamCodecSupport.write_unsigned(bad_header, 0xFFFFFFFF, 32)
    BitStreamCodecSupport.write_unsigned(bad_header, 0, 32)
    assert_invalid(/Invalid frame-of-reference header/) do
      FrameOfReference.read_longs(ByteArrayBitInputStream.new(bad_header.to_bytes))
    end
  end

  def test_lzw_invalid_dictionary_code_and_empty_data_branch
    codec = LzwCodec.new
    invalid = out_stream
    BitStreamCodecSupport.write_unsigned(invalid, LzwCodec::FIRST_CODE, LzwCodec::CODE_BITS)
    assert_invalid(/Invalid LZW dictionary code/) do
      decode(codec, invalid.to_bytes, 1)
    end

    output = out_stream
    codec.encode_to(output, EmptyReadInput.new, 1)
    assert_equal LzwCodec::END_CODE,
                 BitStreamCodecSupport.read_unsigned(
                   ByteArrayBitInputStream.new(output.to_bytes), LzwCodec::CODE_BITS
                 )
  end

  def test_snappy_decode_copy_validation_and_literal_lengths
    codec = SnappyCodec.new
    bad_offset = [8, 0x0C].pack("C*") + "abcd".b + [0x01, 0].pack("C*")
    assert_invalid(/copy offset invalid/) { decode(codec, bad_offset, nil) }

    bad_length = [5, 0x0C].pack("C*") + "abcd".b + [0x01, 4].pack("C*")
    assert_invalid(/copy length exceeds/) { decode(codec, bad_length, nil) }

    data = Object.new
    data.define_singleton_method(:byteslice) { |*_args| "".b }
    two = SimpleOutput.new
    codec.send(:emit_literal, two, data, 0, 300)
    assert_equal 1 + 2, two.bytes.bytesize
    three = SimpleOutput.new
    codec.send(:emit_literal, three, data, 0, 65_537)
    assert_equal 1 + 3, three.bytes.bytesize
    four = SimpleOutput.new
    codec.send(:emit_literal, four, data, 0, 16_777_217)
    assert_equal 1 + 4, four.bytes.bytesize
  end

  def test_byte_stream_split_nil_and_move_to_front_errors
    assert_invalid(/Output and values must not be null/) do
      ByteStreamSplit.write_floats(nil, [])
    end
    assert_invalid(/Output and values must not be null/) do
      ByteStreamSplit.write_floats(out_stream, nil)
    end
    assert_invalid(/Input must not be null/) { ByteStreamSplit.read_floats(nil) }
    assert_invalid(/Output and values must not be null/) do
      ByteStreamSplit.write_doubles(nil, [])
    end
    assert_invalid(/Output and values must not be null/) do
      ByteStreamSplit.write_doubles(out_stream, nil)
    end
    assert_invalid(/Input must not be null/) { ByteStreamSplit.read_doubles(nil) }

    codec = MoveToFrontCodec.new
    assert_invalid(/Symbol not found in table/) do
      codec.send(:find_position, [1, 2], 3)
    end
  end

  def test_bpe_expansion_guards_and_emit_tokens_limits
    codec = BpeCodec.new

    assert_invalid(/BPE merge references invalid token/) do
      codec.send(:build_expansions, [[-258, 0]])
    end

    merges = [[0, 1]]
    (1..22).each { |index| merges << [255 + index, 255 + index] }
    assert_invalid(/BPE expansion too large/) do
      codec.send(:build_expansions, merges)
    end

    input = ByteArrayBitInputStream.new("\x00".b)
    assert_invalid(/Token has no BPE expansion/) do
      codec.send(:emit_tokens, out_stream, input, 1, 8, [nil])
    end

    huge = Object.new
    huge.define_singleton_method(:bytesize) { 1 << 31 }
    assert_invalid(/BPE decoded output too large/) do
      codec.send(
        :emit_tokens, out_stream, ByteArrayBitInputStream.new("\x00".b), 1, 8, [huge]
      )
    end
  end

  def test_roaring_bitmap_uncovered_paths
    assert_invalid(/must be an Integer/) { RoaringBitmap.new.add("x") }
    assert_invalid(/Other bitmap must not be null/) do
      RoaringBitmap.new.or(nil)
    end
    assert_invalid(/BitInputStream must not be null/) { RoaringBitmap.read_from(nil) }

    array = RoaringBitmap::ArrayContainer.new([1])
    assert_same array, array.remove(2)

    bitmap_container = RoaringBitmap::BitmapContainer.new
    bitmap_container.set_bit(1)
    bitmap_container.set_bit(1)
    assert_same bitmap_container, bitmap_container.remove(2)

    assert_equal "#<DCP::RoaringBitmap [1]>", RoaringBitmap.from_values([1]).inspect
    assert_equal RoaringBitmap.from_values([1]).hash, RoaringBitmap.from_values([1]).hash

    disjoint = RoaringBitmap.from_values([1]) & RoaringBitmap.from_values([2])
    assert disjoint.empty?

    large = RoaringBitmap.from_values(0...5000) & RoaringBitmap.from_values(0...5000)
    assert_equal 5000, large.cardinality

    single = RoaringBitmap.from_values([1])
    assert single.remove(1)
    assert single.empty?

    zero_bitmap_container = out_stream
    BitStreamCodecSupport.write_unsigned(zero_bitmap_container, 1, 32)
    BitStreamCodecSupport.write_unsigned(zero_bitmap_container, 0, 16)
    zero_bitmap_container.write_bit(Bit::TRUE)
    BitStreamCodecSupport.write_unsigned(zero_bitmap_container, 0, 32)
    1024.times do
      BitStreamCodecSupport.write_fixed_width(zero_bitmap_container, 0, 64)
    end
    decoded_zero_bitmap = RoaringBitmap.read_from(
      ByteArrayBitInputStream.new(zero_bitmap_container.to_bytes)
    )
    assert decoded_zero_bitmap.empty?

    zero_array_container = out_stream
    BitStreamCodecSupport.write_unsigned(zero_array_container, 1, 32)
    BitStreamCodecSupport.write_unsigned(zero_array_container, 0, 16)
    zero_array_container.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(zero_array_container, 0, 32)
    decoded_zero_array = RoaringBitmap.read_from(
      ByteArrayBitInputStream.new(zero_array_container.to_bytes)
    )
    assert decoded_zero_array.empty?
  end

  def test_zstandard_frame_validation_and_block_paths
    codec = ZstandardCodec.new
    magic = ZstandardCodec::MAGIC.pack("C*")

    mismatch = magic + [0xA0, 1, 0, 0, 0, 1, 0, 0].pack("C*")
    assert_invalid(/content size mismatch/) { decode(codec, mismatch, nil) }

    huge_fcs = magic + [0xE0].pack("C*") + ([0, 0, 0, 0, 1, 0, 0, 0].pack("C*"))
    assert_invalid(/content size out of range/) { decode(codec, huge_fcs, nil) }

    negative_fcs = magic + [0xE0].pack("C*") + (([0xFF] * 8).pack("C*"))
    assert_invalid(/content size out of range/) { decode(codec, negative_fcs, nil) }

    single_segment_zero_flag = magic + [0x20, 1, 9, 0, 0].pack("C*") + "A".b
    assert_equal "A".b, decode(codec, single_segment_zero_flag, nil)

    rle_zero = magic + [0xA0, 0, 0, 0, 0, 3, 0, 0, 0].pack("C*")
    assert_equal "".b, decode(codec, rle_zero, nil)

    over_flowing = Class.new(ZstandardCodec) do
      private

      def decode_block(_input, _output, _block_type, _block_size)
        1 << 32
      end
    end
    frame = magic + [0x00, 0x00, 1, 0, 0].pack("C*")
    output = out_stream
    assert_invalid(/output too large/) do
      over_flowing.new.decode_from(
        ByteArrayBitInputStream.new(frame), output, nil
      )
    end

    data = "a" * 70_000
    encoded = encode(codec, data, data.bytesize)
    assert_equal data, decode(codec, encoded, data.bytesize)
  end

  def test_token_arithmetic_hint_and_normalization_branches
    distribution = RowDistribution.new([[0.25, 0.75]])
    first = TokenArithmeticHint.new(1, 2, distribution)
    second = TokenArithmeticHint.new(1, 2, distribution)
    assert_equal first, second
    refute first == Object.new
    assert_equal first.hash, second.hash
    assert_invalid(/must implement probability/) do
      TokenArithmeticHint.new(1, 2, Object.new)
    end

    codec = TokenArithmeticCodec.new
    assert_invalid(/must be a TokenArithmeticHint/) do
      codec.encode("a".b, Object.new)
    end

    over_rows = RowDistribution.new([[0.2, 0.4, 0.1, 0.1, 0.1, 0.1]])
    over_hint = TokenArithmeticHint.new(1, 6, over_rows)
    _cumulative, frequencies = codec.send(:build_table, over_hint, 0)
    assert_equal TokenArithmeticCodec::TOTAL, frequencies.sum

    under_rows = RowDistribution.new([[0.19, 0.2, 0.2, 0.2, 0.21]])
    under_hint = TokenArithmeticHint.new(1, 5, under_rows)
    _cumulative, frequencies = codec.send(:build_table, under_hint, 0)
    assert_equal TokenArithmeticCodec::TOTAL, frequencies.sum

    zero_rows = RowDistribution.new([[1.0, 0.0]])
    zero_hint = TokenArithmeticHint.new(1, 2, zero_rows)
    with_fake_decoder(TokenArithmeticCodec::TOTAL) do
      assert_invalid(/has no symbol/) do
        codec.decode_from(
          ByteArrayBitInputStream.new("".b), out_stream, zero_hint
        )
      end
    end
  end

  def test_prefix_codec_support_node_and_payload_branches
    assert_invalid(/children must not be null/) do
      PrefixCodecSupport::Node.internal(nil, PrefixNode.leaf(1, 1))
    end

    leaf = PrefixNode.leaf(65, 2)
    other = PrefixNode.leaf(66, 1)
    internal = PrefixNode.internal(leaf, other)
    assert leaf.is_leaf?
    refute internal.is_leaf?
    assert_equal true, leaf.is_leaf
    assert_equal false, internal.is_leaf
    assert_equal internal,
                 PrefixCodecSupport::Node.internal(PrefixNode.leaf(65, 2), PrefixNode.leaf(66, 1))
    refute internal == leaf
    refute internal == Object.new
    assert_equal internal.hash,
                 PrefixCodecSupport::Node.internal(PrefixNode.leaf(65, 2),
                                                   PrefixNode.leaf(66, 1)).hash

    output = out_stream
    assert_invalid(/Input must not be null/) do
      PrefixCodecSupport.encode_payload(output, nil, leaf)
    end
    assert_invalid(/Output must not be null/) do
      PrefixCodecSupport.encode_payload(nil, [65], leaf)
    end
    assert_nil PrefixCodecSupport.encode_payload(output, "".b, nil)
    array_output = out_stream
    assert_nil PrefixCodecSupport.encode_payload(array_output, [65], leaf)

    malformed_tree = PrefixCodecSupport::Node.new(-1, 3, 0, nil, leaf)
    assert_invalid(/Malformed prefix tree/) do
      PrefixCodecSupport.encode_payload(out_stream, "A".b, malformed_tree)
    end
    assert_invalid(/Malformed prefix tree/) do
      PrefixCodecSupport.send(:fill_code_paths, malformed_tree, "", Array.new(256))
    end

    assert_invalid(/Input must not be null/) do
      PrefixCodecSupport.decode_payload(nil, output, 1)
    end
    assert_invalid(/Output must not be null/) do
      PrefixCodecSupport.decode_payload(MockBitInputStream.new("0"), nil, 1)
    end
    assert_nil PrefixCodecSupport.decode_payload(MockBitInputStream.new(""), output, 0)

    assert_invalid(/Symbol out of range/) do
      PrefixCodecSupport.send(:fill_code_paths, PrefixNode.leaf(-1, 1), "", Array.new(256))
    end
    assert_invalid(/Symbol out of range/) do
      PrefixCodecSupport.send(:fill_code_paths, PrefixNode.leaf(256, 1), "", Array.new(256))
    end

    assert_invalid(/Invalid prefix code in stream/) do
      PrefixCodecSupport.send(:decode_symbol, MockBitInputStream.new("0"), malformed_tree)
    end
    assert_invalid(/Prefix tree is too deep/) do
      PrefixCodecSupport.send(:read_tree, MockBitInputStream.new(""),
                              PrefixCodecSupport::MAXIMUM_TREE_DEPTH + 1)
    end

    assert_nil PrefixCodecSupport.build_tree_from_frequencies(Array.new(256, 0))
    refute_nil PrefixCodecSupport.build_tree_from_frequencies(
      [1] + Array.new(255, 0)
    )
  end

  def test_ppm_rescale_and_decode_range_error
    context = PpmCodec::Context.new
    17_000.times { context.increment(0) }
    assert_operator context.total, :>, 0
    assert_equal 1, context.distinct

    with_fake_decoder(PpmCodec::SYMBOL_COUNT) do
      assert_invalid(/order -1 value out of range/) do
        PpmCodec.new.decode_from(
          ByteArrayBitInputStream.new("".b), out_stream, 1
        )
      end
    end
  end

  def test_ngram_rescale_and_decode_symbol_error
    context = NgramCodec::Context.new
    17_000.times { context.increment(0) }
    assert_operator context.total, :>, 0

    with_fake_decoder(NgramCodec::SYMBOL_COUNT) do
      assert_invalid(/decoded symbol out of range/) do
        NgramCodec.new.decode_from(
          ByteArrayBitInputStream.new("\x04".b), out_stream, 1
        )
      end
    end
  end

  def test_tans_spread_mode_private_tables_and_state_errors
    assert_invalid(/Invalid spread mode/) { SpreadMode.normalize("bad") }

    codec = TansCodec.new
    assert_invalid(/absent from tANS table/) do
      codec.send(:find_encode_entry, [], 0)
    end
    entry = TansCodec::EncodeEntry.new(0, 0, 0)
    assert_invalid(/not covered/) do
      codec.send(:find_encode_entry, [entry], 1)
    end
    assert_invalid(/not covered/) do
      codec.send(:find_encode_entry, [entry], -1)
    end

    assert_raises(InvalidStateError) do
      codec.send(:build_decode_table, Array.new(256, 0), Array.new(4096, 0))
    end

    decode_table = TansCodec::DecodeTable.new(
      Array.new(4096, 0), Array.new(4096, 0), Array.new(4096, 0)
    )
    assert_raises(InvalidStateError) do
      codec.send(:build_encode_table, decode_table)
    end

    initial_header = [0, 1, 65, 0x10, 0].pack("C*")
    assert_invalid(/initial state is out of range/) do
      codec.decode_from(
        OverBitInput.new(initial_header), out_stream, 1
      )
    end

    two_symbol_header = [0, 2, 65, 0x08, 0, 66, 0x08, 0].pack("C*")
    assert_invalid(/transition state is out of range/) do
      codec.decode_from(
        SwitchingBitInput.new(two_symbol_header, 12, 5000), out_stream, 1
      )
    end
  end

  def test_tunstall_tree_and_code_errors
    codec = TunstallCodec.new

    capacity = out_stream
    BitStreamCodecSupport.write_unsigned(capacity, 1, 8)
    BitStreamCodecSupport.write_unsigned(capacity, 2, 16)
    BitStreamCodecSupport.write_unsigned(capacity, 65, 8)
    BitStreamCodecSupport.write_unsigned(capacity, 66, 8)
    capacity.write_bit(Bit::TRUE)
    capacity.write_bit(Bit::TRUE)
    capacity.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(capacity, 65, 8)
    capacity.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(capacity, 66, 8)
    capacity.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(capacity, 65, 8)
    assert_invalid(/dictionary exceeds code capacity/) do
      decode(codec, capacity.to_bytes, 1)
    end

    bad_index = out_stream
    BitStreamCodecSupport.write_unsigned(bad_index, 4, 8)
    BitStreamCodecSupport.write_unsigned(bad_index, 1, 16)
    BitStreamCodecSupport.write_unsigned(bad_index, 65, 8)
    bad_index.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(bad_index, 65, 8)
    BitStreamCodecSupport.write_unsigned(bad_index, 5, 4)
    assert_invalid(/code index out of range/) do
      decode(codec, bad_index.to_bytes, 1)
    end

    leaf = TunstallCodec::Node.new(65, nil, 0.0, 0)
    internal = TunstallCodec::Node.new(-1, [leaf], 0.0, 0)
    assert_nil codec.send(:find_child, nil, 65, [65])
    assert_nil codec.send(:find_child, leaf, 65, [65])
    assert_nil codec.send(:find_child, internal, 99, [65])

    assert_invalid(/Tunstall tree is too deep/) do
      codec.send(:write_tree, out_stream, leaf, TunstallCodec::MAXIMUM_TREE_DEPTH + 1)
    end
    assert_invalid(/Tunstall tree is too deep/) do
      codec.send(:read_tree, ByteArrayBitInputStream.new("".b), 1,
                 TunstallCodec::MAXIMUM_TREE_DEPTH + 1)
    end

    nil_find = Class.new(TunstallCodec) do
      def initialize(target)
        super(code_bits: 8)
        @target = target
      end

      private

      def find_child(node, symbol, alphabet)
        return nil if symbol == @target && node && node.children

        super
      end
    end
    assert_invalid(/Symbol cannot be encoded/) do
      encode(nil_find.new(65), "A".b)
    end
    assert_invalid(/Unable to pad partial Tunstall phrase/) do
      encode(nil_find.new(0), "A".b)
    end
  end

  def test_dmc_model_state_cap_path
    model = DmcCodec::Model.new
    state = model.current
    state.zero_count = 600
    state.one_count = 600
    model.instance_variable_set(:@total_states, DmcCodec::MAXIMUM_STATES)
    model.after_bit(0)
    assert_equal 301, state.zero_count
    assert_equal 300, state.one_count
    assert_equal DmcCodec::MAXIMUM_STATES, model.total_states
  end

  def test_ans_support_table_sum_validation
    original = AnsFrequencyTable.method(:normalize)
    AnsFrequencyTable.define_singleton_method(:normalize) do |_counts, _total|
      Array.new(256, 0)
    end
    begin
      assert_raises(InvalidStateError) do
        AnsCodecSupport.build_tables("a".b)
      end
    ensure
      AnsFrequencyTable.define_singleton_method(:normalize, original)
    end
  end

  def test_acb_out_of_range_index_and_duplicate_miss
    codec = AcbCodec.new
    base = encode(codec, "abcdabcd".b, 8)

    hit_out_of_range = out_stream
    hit_out_of_range.write_bytes(base)
    hit_out_of_range.write_bit(Bit::TRUE)
    UnaryInteger.new(1).write_to(hit_out_of_range)
    assert_invalid(/ACB index out of range/) do
      codec.decode(hit_out_of_range.to_bytes, 9)
    end

    duplicate_miss = out_stream
    duplicate_miss.write_bytes(base)
    duplicate_miss.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(duplicate_miss, "a".ord, 8)
    assert_equal "abcdabcda".b, codec.decode(duplicate_miss.to_bytes, 9)
  end

  def test_burrows_wheeler_result_equality_hash_and_type_errors
    result = BurrowsWheelerCodec.forward("banana".b)
    same = BwtResult.new("nnbaaa".b, 3)
    assert_equal result, same
    refute result == Object.new
    assert_equal result.hash, same.hash
    assert_invalid(/Input must be a String/) do
      BurrowsWheelerCodec.forward(123)
    end
    assert_invalid(/Last column must be a String/) do
      BurrowsWheelerCodec.inverse(123, 0)
    end
  end

  def test_ctw_numeric_helpers
    minus_inf = -Float::INFINITY
    assert_equal(-2.0, CtwCodec.log_add_exp(minus_inf, -2.0))
    assert_equal(-2.0, CtwCodec.log_add_exp(-2.0, minus_inf))

    assert_equal 1, CtwCodec.scaled_zero_probability(Float::NAN, 0.0)
    assert_equal 1, CtwCodec.scaled_zero_probability(20.0, 0.0)
    clamped = CtwCodec.scaled_zero_probability(0.0, 1.0)
    assert_equal 65_535, clamped
    near_one = CtwCodec.scaled_zero_probability(0.0, Math.log(0.999999999))
    assert_equal CtwCodec::BINARY_TOTAL - 1, near_one
  end

  def test_cabac_model_rescale
    model = CabacCodec::BinaryModel.new
    model.update(0, 0)
    model.zero_counts[0] = CabacCodec::RESCALE_THRESHOLD
    model.update(0, 1)
    assert_equal 16_384, model.zero_counts[0]
    assert_equal 1, model.one_counts[0]

    other = CabacCodec::BinaryModel.new
    other.one_counts[1] = CabacCodec::RESCALE_THRESHOLD - 1
    other.update(1, 1)
    assert_equal 1, other.zero_counts[1]
    assert_equal 16_384, other.one_counts[1]
  end
end
