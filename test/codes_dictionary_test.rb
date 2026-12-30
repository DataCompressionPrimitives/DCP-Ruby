# frozen_string_literal: true

require_relative "test_helper"
require "digest"
require "dcp/entities/codes/dictionary"

class CodesDictionaryTest < Minitest::Test
  include DCP

  LONG_MAX = (1 << 63) - 1
  LONG_MIN = -(1 << 63)
  INT_MAX = (1 << 31) - 1

  def encode(codec, data, hint)
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(data), hint)
    output.to_bytes
  end

  def decode(codec, encoded, hint)
    output = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(encoded), output, hint)
    output.to_bytes
  end

  def roundtrip(codec, data)
    decode(codec, encode(codec, data, data.bytesize), data.bytesize)
  end

  def encode_dictionary(codec, data, hint)
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(data), hint)
    output.to_bytes
  end

  def decode_dictionary(codec, encoded, hint)
    output = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(encoded), output, hint)
    output.to_bytes
  end

  def assert_invalid(pattern = nil)
    error = assert_raises(InvalidArgumentError) { yield }
    assert_match(pattern, error.message) if pattern
    error
  end

  def dictionary_inputs
    all_bytes = (0...256).to_a.pack("C*")
    pattern = ("abcde" * 410)[0, 2048].b
    repeated = "q" * 10_000
    [
      "Dictionary encoding: BPE, n-gram, LZ, Snappy, Zstandard, Brotli.".b,
      "abracadabra abracadabra abracadabra".b,
      "".b,
      [7].pack("C"),
      all_bytes,
      pattern,
      repeated
    ]
  end

  def float32_bits(value)
    [value].pack("g").unpack1("N")
  end

  def double_bits(value)
    [value].pack("G").unpack1("Q>")
  end

  def assert_float_bits_equal(expected, actual)
    assert_equal expected.length, actual.length
    expected.zip(actual).each do |left, right|
      assert_equal float32_bits(left), float32_bits(right)
    end
  end

  def assert_double_bits_equal(expected, actual)
    assert_equal expected.length, actual.length
    expected.zip(actual).each do |left, right|
      assert_equal double_bits(left), double_bits(right)
    end
  end

  def test_run_length_wire_vector_roundtrip_and_errors
    codec = RunLengthCodec.new
    input = "aaaaabbbccd".b
    encoded = encode(codec, input, input.bytesize)
    assert_equal [97, 0, 5, 98, 0, 3, 99, 0, 2, 100, 0, 1].pack("C*"), encoded
    assert_equal input, decode(codec, encoded, input.bytesize)
    assert_equal "".b, roundtrip(codec, "".b)

    long_run = "x" * 70_000
    long_encoded = encode(codec, long_run, long_run.bytesize)
    assert_equal [120, 0xFF, 0xFF, 120, 0x11, 0x71].pack("C*"), long_encoded
    assert_equal long_run, decode(codec, long_encoded, long_run.bytesize)
    assert_equal (0...256).to_a.pack("C*"), roundtrip(codec, (0...256).to_a.pack("C*"))

    assert_invalid(/Run-length length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_invalid(/Run-length length hint must be non-negative/) { encode(codec, "".b, -1) }
    assert_raises(InvalidStateError) { decode(codec, [1, 0].pack("C*"), 1) }
    assert_invalid(/Run length zero is invalid/) { decode(codec, [1, 0, 0].pack("C*"), 1) }
    assert_invalid(/Run length exceeds hinted output size/) { decode(codec, [1, 0, 2].pack("C*"), 1) }
  end

  def test_move_to_front_known_vectors_and_validation
    codec = MoveToFrontCodec.new
    repeated = "aaaa".b
    repeated_encoded = encode(codec, repeated, repeated.bytesize)
    assert_equal [97, 0, 0, 0].pack("C*"), repeated_encoded
    assert_equal repeated, decode(codec, repeated_encoded, repeated.bytesize)
    assert_equal "banana".b, roundtrip(codec, "banana".b)
    all_bytes = (0...(256 * 3)).map { |index| index % 256 }.pack("C*")
    assert_equal all_bytes, roundtrip(codec, all_bytes)
    assert_equal "".b, roundtrip(codec, "".b)

    assert_invalid(/MTF length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_raises(InvalidStateError) { decode(codec, "".b, 1) }
  end

  def test_delta_transform_and_bitstream
    values = [100, 103, 100, 50, -25, -25, 0]
    deltas = DeltaCodec.encode(values)
    assert_equal [100, 3, -3, -50, -75, 0, 25], deltas
    assert_equal values, DeltaCodec.decode(deltas)
    assert_equal [], DeltaCodec.encode([])
    assert_equal [], DeltaCodec.decode([])

    output = ByteArrayBitOutputStream.new
    DeltaCodec.write_to(output, values, 10)
    encoded = output.to_bytes
    assert_equal values, DeltaCodec.read_from(ByteArrayBitInputStream.new(encoded), 10)

    assert_invalid(/Values must not be null/) { DeltaCodec.encode(nil) }
    assert_invalid(/Deltas must not be null/) { DeltaCodec.decode(nil) }
    assert_invalid(/Delta value out of range/) { DeltaCodec.encode([LONG_MAX, -2]) }
    assert_invalid(/Delta decoded value out of range/) { DeltaCodec.decode([LONG_MAX, 1]) }
    assert_invalid(/Delta width must be in range 1-64/) do
      DeltaCodec.write_to(ByteArrayBitOutputStream.new, [1], 0)
    end
    assert_invalid(/Delta width must be in range 1-64/) do
      DeltaCodec.read_from(ByteArrayBitInputStream.new("".b), 65)
    end
    bad = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad, INT_MAX + 1, 32)
    assert_invalid(/Delta count out of range/) do
      DeltaCodec.read_from(ByteArrayBitInputStream.new(bad.to_bytes), 8)
    end
  end

  def test_stream_delta_wire_vectors_and_roundtrips
    codec = StreamDeltaEncoder.new
    assert_equal [1, 1, 1, 1, 1].pack("C*"), encode(codec, [1, 2, 3, 4, 5].pack("C*"), 5)
    assert_equal [9, 0, 0, 0, 0].pack("C*"), encode(codec, ([9] * 5).pack("C*"), 5)
    ["".b, [1, 2, 3, 4, 5].pack("C*"), ([9] * 5).pack("C*"),
     (0...256).to_a.pack("C*")].each do |data|
      assert_equal data, roundtrip(codec, data)
    end

    assert_invalid(/Stream delta length hint must be non-negative/) do
      encode(codec, "".b, nil)
    end
    assert_invalid { decode(codec, "".b, -1) }
  end

  def test_frame_of_reference_ints_longs_and_validation
    ints = (0...256).to_a
    int_output = ByteArrayBitOutputStream.new
    FrameOfReference.write_ints(int_output, ints, 128)
    assert_equal ints, FrameOfReference.read_ints(
      ByteArrayBitInputStream.new(int_output.to_bytes)
    )

    longs = [1000, 1001, 1001, 1002, 1005, 1010, 1_000_000, 1_000_005]
    long_output = ByteArrayBitOutputStream.new
    FrameOfReference.write_longs(long_output, longs, 4)
    assert_equal longs, FrameOfReference.read_longs(
      ByteArrayBitInputStream.new(long_output.to_bytes)
    )

    negative = [-50, -49, -48, -10, 0, 20]
    negative_output = ByteArrayBitOutputStream.new
    FrameOfReference.write_longs(negative_output, negative, 0)
    assert_equal negative, FrameOfReference.read_longs(
      ByteArrayBitInputStream.new(negative_output.to_bytes)
    )

    empty_output = ByteArrayBitOutputStream.new
    FrameOfReference.write_ints(empty_output, [], 0)
    assert_equal [], FrameOfReference.read_ints(
      ByteArrayBitInputStream.new(empty_output.to_bytes)
    )

    int_min_max = [-(1 << 31), (1 << 31) - 1]
    extremes_output = ByteArrayBitOutputStream.new
    FrameOfReference.write_ints(extremes_output, int_min_max, 0)
    assert_equal int_min_max, FrameOfReference.read_ints(
      ByteArrayBitInputStream.new(extremes_output.to_bytes)
    )

    long_extremes = [LONG_MIN, LONG_MIN + 1, LONG_MIN + (1 << 62)]
    long_extremes_output = ByteArrayBitOutputStream.new
    FrameOfReference.write_longs(long_extremes_output, long_extremes, 0)
    assert_equal long_extremes, FrameOfReference.read_longs(
      ByteArrayBitInputStream.new(long_extremes_output.to_bytes)
    )

    assert_invalid(/FOR residual exceeds 63 bits/) do
      FrameOfReference.write_longs(ByteArrayBitOutputStream.new, [LONG_MIN, LONG_MAX], 0)
    end
    bad_header = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_header, 0xFFFFFFFF, 32)
    BitStreamCodecSupport.write_unsigned(bad_header, 0, 32)
    assert_invalid(/Invalid frame-of-reference header/) do
      FrameOfReference.read_ints(ByteArrayBitInputStream.new(bad_header.to_bytes))
    end
    bad_width = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_width, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_width, 0, 32)
    BitStreamCodecSupport.write_fixed_width(bad_width, 0, 32)
    BitStreamCodecSupport.write_unsigned(bad_width, 33, 8)
    assert_invalid(/Invalid FOR bit width/) do
      FrameOfReference.read_ints(ByteArrayBitInputStream.new(bad_width.to_bytes))
    end
    bad_long_width = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_long_width, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_long_width, 0, 32)
    BitStreamCodecSupport.write_fixed_width(bad_long_width, 0, 64)
    BitStreamCodecSupport.write_unsigned(bad_long_width, 64, 8)
    assert_invalid(/Invalid FOR bit width/) do
      FrameOfReference.read_longs(ByteArrayBitInputStream.new(bad_long_width.to_bytes))
    end
    assert_invalid { FrameOfReference.write_ints(ByteArrayBitOutputStream.new, [1 << 31], 0) }
  end

  def test_byte_stream_split_wire_vector_and_raw_bit_roundtrips
    float_output = ByteArrayBitOutputStream.new
    ByteStreamSplit.write_floats(float_output, [1.0])
    assert_equal [0, 0, 0, 1, 0, 0, 0x80, 0x3F].pack("C*"), float_output.to_bytes

    floats = [0.0, -0.0, 1.5, Float::NAN, Float::INFINITY, -12.25]
    float_output = ByteArrayBitOutputStream.new
    ByteStreamSplit.write_floats(float_output, floats)
    decoded_floats = ByteStreamSplit.read_floats(
      ByteArrayBitInputStream.new(float_output.to_bytes)
    )
    assert_float_bits_equal floats, decoded_floats

    doubles = [0.0, -0.0, 3.141592653589793, Float::NAN, -Float::INFINITY, 42.125]
    double_output = ByteArrayBitOutputStream.new
    ByteStreamSplit.write_doubles(double_output, doubles)
    decoded_doubles = ByteStreamSplit.read_doubles(
      ByteArrayBitInputStream.new(double_output.to_bytes)
    )
    assert_double_bits_equal doubles, decoded_doubles

    empty_output = ByteArrayBitOutputStream.new
    ByteStreamSplit.write_doubles(empty_output, [])
    assert_equal [], ByteStreamSplit.read_doubles(
      ByteArrayBitInputStream.new(empty_output.to_bytes)
    )

    bad_count = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_count, 0xFFFFFFFF, 32)
    assert_invalid(/Invalid byte-stream-split count/) do
      ByteStreamSplit.read_floats(ByteArrayBitInputStream.new(bad_count.to_bytes))
    end
    assert_invalid(/Invalid byte-stream-split count/) do
      ByteStreamSplit.read_doubles(ByteArrayBitInputStream.new(bad_count.to_bytes))
    end
  end

  def test_alp_codec_bit_exact_roundtrips_and_validation
    doubles = [12.34, 56.78, -0.0, 100.0, Float::NAN, Float::INFINITY, 0.0001]
    double_output = ByteArrayBitOutputStream.new
    AlpCodec.write_doubles(double_output, doubles)
    decoded_doubles = AlpCodec.read_doubles(
      ByteArrayBitInputStream.new(double_output.to_bytes)
    )
    assert_double_bits_equal doubles, decoded_doubles

    floats = [1.25, -3.5, 0.0, 100_000.0, Float::NAN, -Float::INFINITY]
    float_output = ByteArrayBitOutputStream.new
    AlpCodec.write_floats(float_output, floats)
    decoded_floats = AlpCodec.read_floats(
      ByteArrayBitInputStream.new(float_output.to_bytes)
    )
    assert_float_bits_equal floats, decoded_floats

    empty_output = ByteArrayBitOutputStream.new
    AlpCodec.write_doubles(empty_output, [])
    assert_equal [], AlpCodec.read_doubles(
      ByteArrayBitInputStream.new(empty_output.to_bytes)
    )

    bad_exponent = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_exponent, 0, 32)
    BitStreamCodecSupport.write_unsigned(bad_exponent, 19, 8)
    assert_invalid(/ALP exponent out of range/) do
      AlpCodec.read_doubles(ByteArrayBitInputStream.new(bad_exponent.to_bytes))
    end
    assert_invalid(/ALP exponent out of range/) do
      AlpCodec.read_floats(ByteArrayBitInputStream.new(bad_exponent.to_bytes))
    end
    bad_count = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_count, 0xFFFFFFFF, 32)
    assert_invalid(/Invalid ALP count/) do
      AlpCodec.read_doubles(ByteArrayBitInputStream.new(bad_count.to_bytes))
    end
  end

  def test_lz77_match_finder_matches_and_validation
    data = "abcabcabcabc".b
    finder = Lz77MatchFinder.new(data, 64, 3, 32, 64)
    refute finder.find_longest_match(0).found?
    assert_equal Lz77MatchFinder::Match::NONE, finder.find_longest_match(0)
    (0...(data.bytesize - 3)).each { |position| finder.insert(position) }
    found = finder.find_longest_match(3)
    assert found.found?
    assert found.is_found?
    assert_equal Lz77MatchFinder::Match.new(9, 3), found
    assert_equal Lz77MatchFinder::Match::NONE, Lz77MatchFinder::Match.new(0, 0)
    assert_equal Lz77MatchFinder::Match.new, Lz77MatchFinder::Match::NONE
    refute Lz77MatchFinder::Match::NONE.is_found?

    small_window = Lz77MatchFinder.new(data, 2, 3, 32, 64)
    (0...(data.bytesize - 3)).each { |position| small_window.insert(position) }
    refute small_window.find_longest_match(3).found?

    default_finder = Lz77MatchFinder.new(data, 64, 3, 32)
    assert_equal Lz77MatchFinder::Match::NONE,
                 default_finder.find_longest_match(data.bytesize - 1)
    default_finder.insert(data.bytesize - 1)
    assert_invalid(/Position out of range/) { finder.find_longest_match(-1) }
    assert_invalid(/Position out of range/) { finder.find_longest_match(data.bytesize) }
    assert_invalid(/Position out of range/) { finder.insert(-1) }
    assert_invalid(/Invalid LZ77 match finder parameters/) do
      Lz77MatchFinder.new(data, 0, 3, 32, 64)
    end
    assert_invalid(/Input must not be null/) do
      Lz77MatchFinder.new(nil, 64, 3, 32, 64)
    end
  end

  def test_lz_brotli_roundtrip_compression_and_malformed
    [LzCodec.new, BrotliCodec.new].each do |codec|
      dictionary_inputs.each { |input| assert_equal input, roundtrip(codec, input) }
    end

    repeated_r = "r" * 10_000
    lz = LzCodec.new
    encoded = encode(lz, repeated_r, repeated_r.bytesize)
    assert_operator encoded.bytesize, :<, repeated_r.bytesize / 10
    assert_equal repeated_r, decode(lz, encoded, repeated_r.bytesize)

    repeated_b = "b" * 10_000
    brotli = BrotliCodec.new
    encoded_b = encode(brotli, repeated_b, repeated_b.bytesize)
    assert_operator encoded_b.bytesize, :<, repeated_b.bytesize / 10
    assert_equal repeated_b, decode(brotli, encoded_b, repeated_b.bytesize)

    assert_invalid(/LZ length hint must be non-negative/) { encode(lz, "".b, nil) }
    assert_invalid(/LZ length hint must be non-negative/) { decode(lz, "".b, -1) }

    bad_lz = ByteArrayBitOutputStream.new
    bad_lz.write_bit(Bit::TRUE)
    BitStreamCodecSupport.write_unsigned(bad_lz, 0, 12)
    BitStreamCodecSupport.write_unsigned(bad_lz, 0, 8)
    assert_invalid(/Invalid LZ distance/) { decode(lz, bad_lz.to_bytes, 4) }

    too_long_lz = ByteArrayBitOutputStream.new
    too_long_lz.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(too_long_lz, 97, 8)
    too_long_lz.write_bit(Bit::TRUE)
    BitStreamCodecSupport.write_unsigned(too_long_lz, 1, 12)
    BitStreamCodecSupport.write_unsigned(too_long_lz, 0, 8)
    assert_invalid(/LZ match exceeds declared output length/) do
      decode(lz, too_long_lz.to_bytes, 2)
    end

    assert_invalid(/Brotli length hint must be non-negative/) { encode(brotli, "".b, nil) }
    bad_brotli = ByteArrayBitOutputStream.new
    bad_brotli.write_bit(Bit::TRUE)
    BitStreamCodecSupport.write_unsigned(bad_brotli, 0, 16)
    BitStreamCodecSupport.write_unsigned(bad_brotli, 0, 8)
    assert_invalid(/Invalid Brotli distance/) { decode(brotli, bad_brotli.to_bytes, 4) }
  end

  def test_lzw_roundtrip_compression_and_validation
    codec = LzwCodec.new
    dictionary_inputs.each { |input| assert_equal input, roundtrip(codec, input) }
    repeated = "a" * 20_000
    encoded = encode(codec, repeated, repeated.bytesize)
    assert_operator encoded.bytesize, :<, repeated.bytesize / 15
    assert_equal repeated, decode(codec, encoded, repeated.bytesize)

    state = 17
    random_data = Array.new(20_000) do
      state = (state * 1_103_515_245 + 12_345) & 0x7FFFFFFF
      (state >> 16) & 0xFF
    end.pack("C*")
    assert_equal random_data, roundtrip(codec, random_data)
    assert_equal "".b, encode(codec, "".b, 0)
    assert_equal "".b, decode(codec, "".b, 0)

    assert_invalid(/LZW length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_invalid(/LZW length hint must be non-negative/) { decode(codec, "".b, -1) }
    assert_invalid(/LZW output exceeds hinted length/) do
      decode(codec, encode(codec, "abc".b, 3), 2)
    end
    assert_invalid(/LZW length mismatch/) do
      decode(codec, encode(codec, "abc".b, 3), 4)
    end
    bad_code = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_code, 4095, 12)
    assert_invalid(/Invalid LZW code/) { decode(codec, bad_code.to_bytes, 1) }
  end

  def test_bpe_roundtrip_compression_and_validation
    codec = BpeCodec.new
    dictionary_inputs.each { |input| assert_equal input, roundtrip(codec, input) }
    repeated = "a" * 4096
    encoded = encode(codec, repeated, repeated.bytesize)
    assert_equal repeated, decode(codec, encoded, repeated.bytesize)
    assert_operator encoded.bytesize, :<, repeated.bytesize / 4
    assert_equal [0, 0, 0, 0].pack("C*"), encode(codec, "".b, 0)

    assert_invalid(/BPE length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_invalid(/BPE length hint/) { encode(codec, "".b, INT_MAX + 1) }

    bad_count = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_count, 0xFFFFFFFF, 32)
    assert_invalid(/Encoded token count out of range/) do
      decode(codec, bad_count.to_bytes, 1)
    end

    bad_width = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_width, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_width, 7, 8)
    assert_invalid(/Unsupported token width/) { decode(codec, bad_width.to_bytes, 1) }

    bad_merge = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_merge, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_merge, 16, 8)
    BitStreamCodecSupport.write_unsigned(bad_merge, 1, 16)
    BitStreamCodecSupport.write_unsigned(bad_merge, 256, 16)
    BitStreamCodecSupport.write_unsigned(bad_merge, 256, 16)
    assert_invalid(/BPE merge references invalid token/) do
      decode(codec, bad_merge.to_bytes, 1)
    end

    bad_token = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_token, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_token, 16, 8)
    BitStreamCodecSupport.write_unsigned(bad_token, 0, 16)
    BitStreamCodecSupport.write_unsigned(bad_token, 256, 16)
    assert_invalid(/Token out of range/) { decode(codec, bad_token.to_bytes, 1) }
  end

  def test_snappy_wire_vectors_roundtrip_compression_and_malformed
    codec = SnappyCodec.new
    assert_equal "\x04\x0Cabcd".b, encode(codec, "abcd".b, 4)
    assert_equal "\x00".b, encode(codec, "".b, 0)
    assert_equal "\x10\x1Cabcdefgh\x1E\x08\x00".b,
                 encode(codec, "abcdefghabcdefgh".b, 16)
    dictionary_inputs.each { |input| assert_equal input, roundtrip(codec, input) }

    repeated = "s" * 10_000
    encoded = encode(codec, repeated, repeated.bytesize)
    assert_operator encoded.bytesize, :<, repeated.bytesize / 10
    assert_equal repeated, decode(codec, encoded, repeated.bytesize)

    assert_equal "abcdabcd".b,
                 decode(codec, [8, 0x0C].pack("C*") + "abcd".b + [0x01, 4].pack("C*"), nil)
    assert_equal "abcdabcd".b,
                 decode(codec, [8, 0x0C].pack("C*") + "abcd".b + [0x0F, 4, 0, 0, 0].pack("C*"), nil)

    malformed = [
      [0x80], [0x80] * 6, [0xFF, 0xFF, 0xFF, 0xFF, 0x0F],
      [1, 0x04], [1, 0xF0], [1, 0xF4, 0xFF, 0xFF, 0xFF, 0xFF],
      [1, 0x00], [8, 1], [8, 0x0C]
    ]
    malformed.each do |bytes|
      assert_raises(Error) { decode(codec, bytes.pack("C*"), nil) }
    end
    assert_invalid(/Snappy length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_invalid(/Snappy length hint/) { encode(codec, "".b, INT_MAX + 1) }
  end

  def test_zstandard_frames_roundtrip_compression_and_malformed
    codec = ZstandardCodec.new
    assert_equal [0x28, 0xB5, 0x2F, 0xFD, 0xA0, 0, 0, 0, 0, 1, 0, 0].pack("C*"),
                 encode(codec, "".b, 0)
    assert_equal [0x28, 0xB5, 0x2F, 0xFD, 0xA0, 4, 0, 0, 0, 0x23, 0, 0, 97].pack("C*"),
                 encode(codec, "aaaa".b, 4)
    assert_equal [0x28, 0xB5, 0x2F, 0xFD, 0xA0, 4, 0, 0, 0, 0x21, 0, 0].pack("C*") + "abcd".b,
                 encode(codec, "abcd".b, 4)
    dictionary_inputs.each { |input| assert_equal input, roundtrip(codec, input) }

    repeated = "w" * 20_000
    encoded = encode(codec, repeated, repeated.bytesize)
    assert_operator encoded.bytesize, :<, repeated.bytesize / 100
    assert_equal repeated, decode(codec, encoded, repeated.bytesize)

    assert_equal "".b,
                 decode(codec, [0x28, 0xB5, 0x2F, 0xFD, 0x00, 0x00, 0x01, 0, 0].pack("C*"), nil)

    data300 = (0...300).map { |index| (index + 1) & 0xFF }.pack("C*")
    fcs2 = [0x28, 0xB5, 0x2F, 0xFD, 0x60, (300 - 256) & 0xFF, ((300 - 256) >> 8) & 0xFF]
    header = 1 | (300 << 3)
    fcs2.concat([header & 0xFF, (header >> 8) & 0xFF, (header >> 16) & 0xFF])
    fcs2_bytes = fcs2.pack("C*") + data300
    assert_equal data300, decode(codec, fcs2_bytes, nil)

    fcs8 = [0x28, 0xB5, 0x2F, 0xFD, 0xE0] + Array.new(8, 0) + [1, 0, 0]
    assert_equal "".b, decode(codec, fcs8.pack("C*"), nil)

    [[0, 0], Array.new(9, 0)].each do |bytes|
      assert_raises(InvalidArgumentError) { decode(codec, bytes.pack("C*"), nil) }
    end
    assert_invalid(/Zstandard magic number/) do
      decode(codec, [0x28, 0xB5, 0x2F, 0x00, 0x00].pack("C*"), nil)
    end
    assert_invalid(/Reserved Zstandard frame header bit/) do
      decode(codec, [0x28, 0xB5, 0x2F, 0xFD, 0x08].pack("C*"), nil)
    end
    assert_invalid(/checksum is not supported/) do
      decode(codec, [0x28, 0xB5, 0x2F, 0xFD, 0x04].pack("C*"), nil)
    end
    assert_invalid(/length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_invalid(/content size out of range/) { encode(codec, "".b, 0x1_0000_0000) }
    assert_invalid(/length hint mismatch/) do
      decode(codec, encode(codec, "abc".b, 3), 4)
    end

    bad_block = [0x28, 0xB5, 0x2F, 0xFD, 0xA0, 1, 0, 0, 0]
    block_header = 1 | (2 << 1) | (1 << 3)
    bad_block.concat([block_header & 0xFF, (block_header >> 8) & 0xFF, (block_header >> 16) & 0xFF])
    assert_invalid(/Compressed Zstandard blocks are not supported/) do
      decode(codec, bad_block.pack("C*"), nil)
    end

    bad_type = [0x28, 0xB5, 0x2F, 0xFD, 0xA0, 1, 0, 0, 0]
    block_header = 1 | (3 << 1) | (1 << 3)
    bad_type.concat([block_header & 0xFF, (block_header >> 8) & 0xFF, (block_header >> 16) & 0xFF])
    assert_invalid(/Reserved Zstandard block type/) do
      decode(codec, bad_type.pack("C*"), nil)
    end

    bad_size = [0x28, 0xB5, 0x2F, 0xFD, 0xA0, 1, 0, 0, 0]
    block_header = 1 | (0 << 1) | (131_073 << 3)
    bad_size.concat([block_header & 0xFF, (block_header >> 8) & 0xFF,
                     (block_header >> 16) & 0xFF])
    assert_invalid(/block size exceeds maximum/) do
      decode(codec, bad_size.pack("C*"), nil)
    end
  end

  def test_fsst_roundtrip_compression_and_malformed
    codec = FsstCodec.new
    ["".b, "a".b, "abcabcabc".b].each do |input|
      assert_equal input, roundtrip(codec, input)
    end
    text = "the data compression primitive string is common and shared dictionary header code. ".b * 20
    encoded = encode(codec, text, text.bytesize)
    assert_equal text, decode(codec, encoded, text.bytesize)
    assert_operator encoded.bytesize, :<, text.bytesize

    assert_invalid(/FSST length hint must be non-negative/) { encode(codec, "".b, nil) }
    assert_invalid(/FSST length hint must be non-negative/) { decode(codec, "".b, -1) }
    assert_invalid(/Invalid FSST symbol length/) { decode(codec, [1, 0].pack("C*"), 1) }
    assert_invalid(/Invalid FSST symbol code/) { decode(codec, [1, 1, 97, 1].pack("C*"), 1) }
    assert_invalid(/FSST symbol exceeds hinted output/) do
      decode(codec, [1, 2, 97, 98, 0].pack("C*"), 1)
    end
  end

  def test_morse_varicode_smaz_and_variable_name
    morse = MorseCodec.new
    assert_equal [0x54, 0xA8, 0x54].pack("C*"), encode(morse, "SOS".b, 3)
    ["SOS".b, "HELLO WORLD 73.".b, "".b].each do |message|
      assert_equal message, roundtrip(morse, message)
    end
    assert_invalid(/Unsupported Morse character/) { encode(morse, "hello".b, 5) }
    assert_invalid(/Morse length hint must be non-negative/) { decode(morse, "".b, -1) }
    bad_morse = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_morse, 0, 2)
    assert_invalid(/Empty Morse character code/) { decode(morse, bad_morse.to_bytes, 1) }

    varicode = VaricodeCodec.new
    assert_equal [0xA0].pack("C*"), encode(varicode, [0, 1].pack("C*"), 2)
    ["Variable length code".b, "".b, (0...256).to_a.pack("C*")].each do |data|
      assert_equal data, roundtrip(varicode, data)
    end
    assert_invalid(/Varicode length hint must be non-negative/) { encode(varicode, "".b, nil) }
    out_of_range = ByteArrayBitOutputStream.new
    EliasGammaInteger.new(256).write_to(out_of_range)
    assert_invalid(/Varicode symbol out of range/) do
      decode(varicode, out_of_range.to_bytes, 1)
    end

    smaz = SmazCodec.new
    text = "the data compression primitive string is common and shared. the data string.".b
    encoded = encode(smaz, text, text.bytesize)
    assert_equal text, decode(smaz, encoded, text.bytesize)
    assert_operator encoded.bytesize, :<, text.bytesize
    assert_equal "".b, roundtrip(smaz, "".b)
    assert_equal (0...256).to_a.pack("C*"), roundtrip(smaz, (0...256).to_a.pack("C*"))
    assert_raises(Error) { decode(smaz, [254].pack("C*"), 1) }
    assert_invalid(/Unknown Smaz code/) { decode(smaz, [253].pack("C*"), 1) }
    assert_invalid(/Smaz literal exceeds hinted output/) do
      decode(smaz, [254, 2, 97, 98].pack("C*"), 1)
    end

    variable = VariableNameCodec.new
    var_text = "longVariableName + longVariableName * longVariableName = result; result++;".b
    var_encoded = encode(variable, var_text, var_text.bytesize)
    assert_equal var_text, decode(variable, var_encoded, var_text.bytesize)
    assert_operator var_encoded.bytesize, :<, var_text.bytesize
    assert_equal "".b, roundtrip(variable, "".b)
    assert_invalid(/Unknown record type/) { decode(variable, [9].pack("C*"), 1) }
    assert_invalid(/Name reference out of range/) { decode(variable, [2, 0, 0].pack("C*"), 1) }
    assert_invalid(/Variable-name length hint must be non-negative/) do
      decode(variable, "".b, -1)
    end
  end

  def test_shared_dictionary_hint_immutability_and_validation
    dictionary = "shared dictionary bytes".b
    hint = SharedDictionaryHint.new(dictionary, 42)
    dictionary.setbyte(0, dictionary.getbyte(0) ^ 0xFF)
    assert_equal "shared dictionary bytes".b, hint.dictionary
    assert_equal Digest::SHA256.digest(hint.dictionary), hint.digest
    assert_equal 42, hint.content_length
    assert_equal hint.dictionary.bytesize + 42, hint.total_length
    assert hint.frozen?
    assert_raises(NoMethodError) { hint.content_length = 1 }

    assert_invalid(/Dictionary must not be null/) { SharedDictionaryHint.new(nil, 1) }
    assert_invalid(/Content length must be non-negative/) { SharedDictionaryHint.new("x".b, -1) }
  end

  def test_dcb_and_dcz_roundtrip_headers_and_rejections
    dictionary = "dictionary shared web assets with rolling matches and stable digests. ".b * 32
    content = "HTTP shared dictionary content: ".b + dictionary + " with change.".b
    hint = SharedDictionaryHint.new(dictionary, content.bytesize)
    dcb = DcbCodec.new
    dcz = DczCodec.new

    dcb_encoded = encode_dictionary(dcb, content, hint)
    dcz_encoded = encode_dictionary(dcz, content, hint)
    assert_operator dcb_encoded.bytesize, :>, 36
    assert_operator dcz_encoded.bytesize, :>, 40
    assert_equal [0xFF, 0x44, 0x43, 0x42].pack("C*"), dcb_encoded.byteslice(0, 4)
    assert_equal [0x5E, 0x2A, 0x4D, 0x18, 0x20, 0, 0, 0].pack("C*"),
                 dcz_encoded.byteslice(0, 8)
    assert_equal Digest::SHA256.digest(dictionary), dcb_encoded.byteslice(4, 32)
    assert_equal Digest::SHA256.digest(dictionary), dcz_encoded.byteslice(8, 32)
    assert_equal content, decode_dictionary(dcb, dcb_encoded, hint)
    assert_equal content, decode_dictionary(dcz, dcz_encoded, hint)

    empty_hint = SharedDictionaryHint.new(dictionary, 0)
    assert_equal "".b,
                 decode_dictionary(dcb, encode_dictionary(dcb, "".b, empty_hint), empty_hint)
    assert_equal "".b,
                 decode_dictionary(dcz, encode_dictionary(dcz, "".b, empty_hint), empty_hint)

    payload = "dictionary payload".b
    payload_hint = SharedDictionaryHint.new(dictionary, payload.bytesize)
    alternate = dictionary.dup
    alternate.setbyte(0, alternate.getbyte(0) ^ 0x01)
    wrong_hint = SharedDictionaryHint.new(alternate, payload.bytesize)
    dcb_payload = encode_dictionary(dcb, payload, payload_hint)
    dcz_payload = encode_dictionary(dcz, payload, payload_hint)
    assert_invalid(/digest mismatch/) { decode_dictionary(dcb, dcb_payload, wrong_hint) }
    assert_invalid(/digest mismatch/) { decode_dictionary(dcz, dcz_payload, wrong_hint) }

    bad_magic = dcb_payload.dup
    bad_magic.setbyte(0, bad_magic.getbyte(0) ^ 1)
    assert_invalid(/Invalid shared-dictionary stream magic/) do
      decode_dictionary(dcb, bad_magic, payload_hint)
    end
    assert_raises(Error) { decode_dictionary(dcb, dcb_payload[0, 3], payload_hint) }
    assert_raises(Error) { decode_dictionary(dcz, dcz_payload[0, 5], payload_hint) }
    assert_invalid(/hint must not be null/) { decode_dictionary(dcb, dcb_payload, nil) }
    assert_invalid(/hint must not be null/) { encode_dictionary(dcb, payload, nil) }
    assert_invalid(/hint must not be null/) { encode_dictionary(dcz, payload, nil) }
  end

  def test_dictionary_transport_headers_and_match_ratio
    dictionary = "dictionary shared web assets with rolling matches and stable digests. ".b * 32
    available = DictionaryTransportSupport.available_dictionary_header(dictionary)
    assert available.start_with?(":") && available.end_with?(":")
    assert_equal ":#{Base64.strict_encode64(Digest::SHA256.digest(dictionary))}:", available
    assert DictionaryTransportSupport.matches_available_dictionary(available, dictionary)
    assert DictionaryTransportSupport.matches_available_dictionary("  #{available}\t", dictionary)
    unpadded = ":#{available[1..-2].sub(/=+\z/, "")}:"
    assert DictionaryTransportSupport.matches_available_dictionary(unpadded, dictionary)
    refute DictionaryTransportSupport.matches_available_dictionary(available, "\x01".b)
    refute DictionaryTransportSupport.matches_available_dictionary("invalid", dictionary)
    refute DictionaryTransportSupport.matches_available_dictionary(":not-base64:", dictionary)

    assert_equal 'match="/assets/*"',
                 DictionaryTransportSupport.use_as_dictionary_header("/assets/*")
    assert DictionaryTransportSupport.use_as_dictionary_matches(
      'match="/assets/*"', "/assets/app.js"
    )
    assert DictionaryTransportSupport.use_as_dictionary_matches(
      'match="/assets/app.js"', "/assets/app.js"
    )
    refute DictionaryTransportSupport.use_as_dictionary_matches(
      'match="/assets/*"', "/other/app.js"
    )
    refute DictionaryTransportSupport.use_as_dictionary_matches("invalid", "/assets/app.js")

    content = "prefix ".b + dictionary + " suffix".b
    ratio = DictionaryTransportSupport.dictionary_match_ratio(dictionary, content)
    assert_operator ratio, :>, 0.8
    assert_equal 0.0,
                 DictionaryTransportSupport.dictionary_match_ratio("\x01\x02".b, content)
    assert_equal 0.0, DictionaryTransportSupport.dictionary_match_ratio(dictionary, "short".b)

    assert_invalid(/Dictionary must not be null/) do
      DictionaryTransportSupport.available_dictionary_header(nil)
    end
    assert_invalid(/Header and dictionary must not be null/) do
      DictionaryTransportSupport.matches_available_dictionary(nil, dictionary)
    end
    assert_invalid(/Header and dictionary must not be null/) do
      DictionaryTransportSupport.matches_available_dictionary(available, nil)
    end
    assert_invalid(/Match pattern must not be null or empty/) do
      DictionaryTransportSupport.use_as_dictionary_header("")
    end
    assert_invalid(/Match pattern must not contain quotes/) do
      DictionaryTransportSupport.use_as_dictionary_header('a"b')
    end
    assert_invalid(/Header and request path must not be null/) do
      DictionaryTransportSupport.use_as_dictionary_matches(nil, "/a")
    end
    assert_invalid(/Header and request path must not be null/) do
      DictionaryTransportSupport.use_as_dictionary_matches('match="a"', nil)
    end
    assert_invalid(/Dictionary and content must not be null/) do
      DictionaryTransportSupport.dictionary_match_ratio(nil, content)
    end
    assert_invalid(/Dictionary and content must not be null/) do
      DictionaryTransportSupport.dictionary_match_ratio(dictionary, nil)
    end
  end

  def test_roaring_bitmap_basic_operations_and_ruby_helpers
    bitmap = RoaringBitmap.new
    assert bitmap.empty?
    assert bitmap.is_empty?
    assert_equal 0, bitmap.cardinality
    assert_equal 0, bitmap.length
    refute bitmap.any?
    bitmap.add(0)
    bitmap.add(65_535)
    bitmap.add(65_536)
    bitmap.add(-1)
    bitmap.add(65_535)
    assert_equal 4, bitmap.cardinality
    assert_equal 4, bitmap.size
    refute bitmap.empty?
    assert bitmap.include?(0)
    assert bitmap.include?(65_535)
    assert bitmap.include?(65_536)
    assert bitmap.include?(-1)
    assert bitmap.contains?(0xFFFFFFFF)
    refute bitmap.contains?(1)
    refute bitmap.include?("x")
    assert_equal [0, 65_535, 65_536, -1], bitmap.to_a
    assert_equal [0, 65_535, 65_536, -1], bitmap.to_list
    assert_equal [0, 65_535, 65_536, -1], bitmap.to_array
    assert_equal [0, 65_535, 65_536, -1], bitmap.each.to_a
    assert bitmap.remove(65_535)
    refute bitmap.remove(65_535)
    assert_equal 3, bitmap.cardinality
    bitmap.discard(1)
    bitmap.clear
    assert bitmap.empty?
    assert_invalid { bitmap.add(1 << 32) }
    assert_invalid { bitmap.contains?(-(1 << 31) - 1) }

    instantiated = RoaringBitmap.new([1, 2, 3])
    assert_equal [1, 2, 3], instantiated.to_a
    first = RoaringBitmap.from_values(0...100)
    second = RoaringBitmap.from_values(50...150)
    union = first | second
    assert_equal 150, union.cardinality
    assert union.contains?(0) && union.contains?(149)
    intersection = first & second
    assert_equal 50, intersection.cardinality
    assert intersection.contains?(50) && intersection.contains?(99)
    refute intersection.contains?(100)
    xor_bitmap = first ^ second
    assert_equal 100, xor_bitmap.cardinality
    assert xor_bitmap.contains?(0) && xor_bitmap.contains?(149)
    refute xor_bitmap.contains?(75)
    assert_equal 50, (first - second).cardinality
    assert_equal union, first.union(second)
    assert_equal intersection, first.intersection(second)
    assert_equal xor_bitmap, first.symmetric_difference(second)

    union_copy = first.copy
    union_copy.or(second)
    assert_equal union, union_copy
    intersection_copy = first.copy
    intersection_copy.and(second)
    assert_equal intersection, intersection_copy
    xor_copy = first.copy
    xor_copy.xor(second)
    assert_equal xor_bitmap, xor_copy
    update = first.copy
    update.update(second)
    assert_equal union, update
    update = first.copy
    update.intersection_update(second)
    assert_equal intersection, update
    update = first.copy
    update.symmetric_difference_update(second)
    assert_equal xor_bitmap, update
  end

  def test_roaring_bitmap_wire_format_and_container_transitions
    bitmap = RoaringBitmap.from_values([0])
    output = MockBitOutputStream.new
    bitmap.write_to(output)
    output.flush_bits
    assert_equal "00000000000000000000000000000001" \
                 "0000000000000000" \
                 "0" \
                 "00000000000000000000000000000001" \
                 "0000000000000000" \
                 "0000000",
                 output.bit_string

    wire = ByteArrayBitOutputStream.new
    bitmap.write_to(wire)
    encoded = wire.to_bytes
    assert_equal "\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00\x80\x00\x00".b, encoded
    assert_equal bitmap, RoaringBitmap.read_from(ByteArrayBitInputStream.new(encoded))
    assert_equal bitmap, RoaringBitmap.new.read_from(ByteArrayBitInputStream.new(encoded))

    boundary_values = [
      0, 1, 65_535, 65_536, 65_537, 0x10000, 0x12345678,
      -(1 << 31), (1 << 31) - 1, -1
    ]
    boundary = RoaringBitmap.from_values(boundary_values)
    wire = ByteArrayBitOutputStream.new
    boundary.write_to(wire)
    decoded_boundary = RoaringBitmap.read_from(
      ByteArrayBitInputStream.new(wire.to_bytes)
    )
    assert_equal boundary, decoded_boundary
    assert_equal boundary.to_a, decoded_boundary.to_a

    promoted = RoaringBitmap.from_values(0...5000)
    assert_equal 5000, promoted.cardinality
    assert promoted.contains?(4999)
    promoted_wire = ByteArrayBitOutputStream.new
    promoted.write_to(promoted_wire)
    decoded_promoted = RoaringBitmap.read_from(
      ByteArrayBitInputStream.new(promoted_wire.to_bytes)
    )
    assert_equal promoted, decoded_promoted
    4900.times { |value| assert promoted.remove(value) }
    assert_equal 100, promoted.cardinality
    assert_equal (4900...5000).to_a, promoted.to_a
    demoted_wire = ByteArrayBitOutputStream.new
    promoted.write_to(demoted_wire)
    assert_equal promoted, RoaringBitmap.read_from(
      ByteArrayBitInputStream.new(demoted_wire.to_bytes)
    )

    large_first = RoaringBitmap.from_values(0...6000)
    large_second = RoaringBitmap.from_values(3000...9000)
    large_and = large_first & large_second
    assert_equal 3000, large_and.cardinality
    assert large_and.contains?(3000) && large_and.contains?(5999)
    refute large_and.contains?(2999) || large_and.contains?(6000)

    assert_invalid(/Encoded Roaring bitmap truncated/) do
      RoaringBitmap.read_from(ByteArrayBitInputStream.new("".b))
    end
    bad_count = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_count, 70_000, 32)
    assert_invalid(/Container count out of range/) do
      RoaringBitmap.read_from(ByteArrayBitInputStream.new(bad_count.to_bytes))
    end
    bad_card = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_card, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_card, 0, 16)
    bad_card.write_bit(Bit::FALSE)
    BitStreamCodecSupport.write_unsigned(bad_card, 4097, 32)
    assert_invalid(/Array container cardinality out of range/) do
      RoaringBitmap.read_from(ByteArrayBitInputStream.new(bad_card.to_bytes))
    end
    bad_bitmap_card = ByteArrayBitOutputStream.new
    BitStreamCodecSupport.write_unsigned(bad_bitmap_card, 1, 32)
    BitStreamCodecSupport.write_unsigned(bad_bitmap_card, 0, 16)
    bad_bitmap_card.write_bit(Bit::TRUE)
    BitStreamCodecSupport.write_unsigned(bad_bitmap_card, 70_000, 32)
    assert_invalid(/Bitmap container cardinality out of range/) do
      RoaringBitmap.read_from(ByteArrayBitInputStream.new(bad_bitmap_card.to_bytes))
    end
  end

  def test_long_hint_contract_rejects_oversized_hints
    oversized = INT_MAX + 1
    codecs = [
      BpeCodec.new, BrotliCodec.new, FsstCodec.new, LzCodec.new, LzwCodec.new,
      SmazCodec.new, SnappyCodec.new, VariableNameCodec.new, RunLengthCodec.new,
      MoveToFrontCodec.new, StreamDeltaEncoder.new, MorseCodec.new, VaricodeCodec.new
    ]
    codecs.each do |codec|
      output = ByteArrayBitOutputStream.new
      error = assert_raises(InvalidArgumentError) do
        codec.encode_to(output, ByteArrayBitInputStream.new("".b), oversized)
      end
      assert_match(/length hint/, error.message)
    end
    assert_raises(InvalidArgumentError) do
      BitStreamCodecSupport.checked_int_length(nil, "Test")
    end
    assert_raises(InvalidArgumentError) do
      BitStreamCodecSupport.checked_int_length(-1, "Test")
    end
    assert_raises(InvalidArgumentError) do
      BitStreamCodecSupport.checked_int_length(oversized, "Test")
    end
  end

  def assert_empty?(bitmap)
    assert_equal 0, bitmap.cardinality
  end
end
