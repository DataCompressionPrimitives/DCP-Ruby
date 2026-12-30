# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/dcp/entities/codes/statistical"

class CodesStatisticalTest < Minitest::Test
  include DCP

  SAMPLE = "banana banana".b
  SMALL = [0, 1, 2, 0, 1, 0, 255].pack("C*")
  TEXT = (
    "Data compression primitives make large data systems practical. " \
    "Data compression primitives are reusable and readable. " \
    "aaaaaaaaaaaaaaaabbbbbbbbccccddeefg"
  ).b
  TUNSTALL_SMALL_HEX = (
    "080004000102fffc0001013fe0000809fe027fe0000809fe01013fe0000809ff0000404ffe0000809fe01013fe0000809fe0" \
    "27fe0000809fe01013ff0000404ff00809ffe0000809fe01013fe0000809fe027fe0000809ff0000404ff013fe0000809ff0" \
    "000404ffe0000809fe01013fe0000809ff0000404ff80002027ff0000404ff00809ff0000404ff80002027fbffe0000809fe" \
    "01013fe0000809fe027fe0000809ff0000404ff013fe0000809ff0000404ffe0000809ff0000404ff013ff0000404ff00809" \
    "ff0000404ff80002027fe0000809ff0000404ff013ff0000404ff80002027f809ffe0000809fe01013fe0000809fe027fe00" \
    "00809ff0000404ff013fe0000809ff0000404fff0000404ff00809ff0000404ff013ff0000404ff80002027f809ff0000404" \
    "ff80002027fa5c88"
  ).freeze

  TUNSTALL_SAMPLE_HEX = (
    "080005002061626ec00208004100080c26237188dc628004061311ba0010400208004061311b8c46e314002030988dd80041" \
    "00080c26237188dd000820010184c46e311bb00080c262374002030988dd0008200104002030988dc62374002030988dd000" \
    "80c26237400208004061311b8c46e8004100080c2623718a0010184c46e8004100080c2623718a0010184c46e80041000820" \
    "010184c46e314002030988dd00080c26237400208004061311b8c46e80041000820010184c46e314002030988dd00080c262" \
    "37400208004061311b8c500080c2623760010184c46e8004061311ba0010400208004061311b8c500080c262374002030988" \
    "dd000820010184c46e311ba00104002030988dc628004061311ba0010400208004061311b8c46e8004061311ba0010184c46" \
    "e9fbf9fbe0"
  ).freeze

  
  class UniformDistribution
    def probability(_position, _token)
      1.0
    end
  end

  class ConstantDistribution
    def initialize(value)
      @value = value
    end

    def probability(_position, _token)
      @value
    end
  end

  class TableDistribution
    def initialize(table)
      @table = table
    end

    def probability(position, token)
      @table[position][token]
    end
  end

  def encode_bytes(codec, data, hint = data.bytesize)
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(data), hint)
    output.to_bytes
  end

  def decode_bytes(codec, data, hint)
    output = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(data), output, hint)
    output.to_bytes
  end

  def round_trip(codec, data)
    decode_bytes(codec, encode_bytes(codec, data), data.bytesize)
  end

  def assert_wire(codec, data, expected_hex, hint = data.bytesize)
    encoded = encode_bytes(codec, data, hint)
    assert_equal expected_hex, encoded.unpack1("H*"), codec.class.name
    assert_equal data, decode_bytes(codec, encoded, hint), codec.class.name
  end

  def test_wire_vectors_sample_text_match_java
    expected = [
      [HuffmanCodec.new, "98710188dd5b4ad8"],
      [ShannonFanoCodec.new, "9866e98841927c90"],
      [CanonicalHuffmanCodec.new, "000000046100016e0002200003620003e93748"],
      [AdaptiveHuffmanCodec.new, "62616c000800f03002000800"],
      [TunstallCodec.new, TUNSTALL_SAMPLE_HEX],
      [ArithmeticCodec.new, "62610e7346a755f3f559906000000000"],
      [RangeCodec.new, "62610dafcd274e434e5371a8c0ea00000000"],
      [AnsCodec.new, "000420013b6107636202766e04ec305d397695b8"],
      [InterleavedAnsCodec.new, "000420013b6107636202766e04ec11bc1920015d1302789e"],
      [TansCodec.new, "000420013b6107636202766e04ec832bf15f80"],
      [TansCodec.new(spread_mode: :contiguous), "000420013b6107636202766e04eca8d9eeb400"],
      [AcbCodec.new, "31184dc61371844062309b8c34"],
      [CabacCodec.new, "6264eb280697cc0000000000"],
      [DmcCodec.new, "6c741dd2afd93be86173e5378e2000000000"],
      [CtwCodec.new, "0871400bade0d62744f339c000000000"],
      [PpmCodec.new, "62b0db829a19e000000000"],
      [NgramCodec.new, "0462616e616e612062616e616e5400000000"],
      [BurrowsWheelerCodec.new, "00000007616e6e6e6e6262612061616161"]
    ]
    expected.each { |codec, hex| assert_wire(codec, SAMPLE, hex) }

    hint = TokenArithmeticHint.new(
      token_count: SAMPLE.bytesize,
      alphabet_size: 256,
      distribution: UniformDistribution.new
    )
    codec = TokenArithmeticCodec.new
    encoded = codec.encode(SAMPLE, hint)
    assert_equal "62616e616e612062616e616e614000000000", encoded.unpack1("H*")
    assert_equal SAMPLE, codec.decode(encoded, hint)
    assert_equal encoded, encode_bytes(codec, SAMPLE, hint)
    assert_equal SAMPLE, decode_bytes(codec, encoded, hint)
  end

  def test_wire_vectors_small_bytes_match_java
    expected = [
      [HuffmanCodec.new, "80201809feb270"],
      [CanonicalHuffmanCodec.new, "00000004000001010002020003ff00035938"],
      [TunstallCodec.new, TUNSTALL_SMALL_HEX],
      [ArithmeticCodec.new, "000201f61f94c800000000"],
      [RangeCodec.new, "000201f619d0bb3a970000000000"],
      [AnsCodec.new, "00040006dc010492020249ff02490ee4f19934"],
      [TansCodec.new, "00040006dc010492020249ff0249d981d0"],
      [AcbCodec.new, "00004040000801fe"],
      [CabacCodec.new, "000aa81b740000000000"],
      [DmcCodec.new, "0f87e8f9dc1000000000"],
      [CtwCodec.new, "082449aa98c000000000"],
      [PpmCodec.new, "0080c084554c00000000"],
      [NgramCodec.new, "04000102000100ff4000000000"],
      [BurrowsWheelerCodec.new, "0000000102ff0100000100"]
    ]
    expected.each { |codec, hex| assert_wire(codec, SMALL, hex) }
  end

  def test_wire_vectors_empty_inputs_match_java
    empty_expected = [
      [HuffmanCodec.new, ""],
      [ShannonFanoCodec.new, ""],
      [CanonicalHuffmanCodec.new, ""],
      [AdaptiveHuffmanCodec.new, ""],
      [TunstallCodec.new, ""],
      [ArithmeticCodec.new, ""],
      [RangeCodec.new, ""],
      [AnsCodec.new, ""],
      [InterleavedAnsCodec.new, ""],
      [TansCodec.new, ""],
      [AcbCodec.new, ""],
      [CabacCodec.new, ""],
      [DmcCodec.new, ""],
      [CtwCodec.new, ""],
      [PpmCodec.new, "4000000000"],
      [NgramCodec.new, "044000000000"],
      [BurrowsWheelerCodec.new, "00000000"]
    ]
    empty_expected.each do |codec, hex|
      encoded = encode_bytes(codec, "".b, 0)
      assert_equal hex, encoded.unpack1("H*"), codec.class.name
      assert_equal "".b, decode_bytes(codec, [hex].pack("H*"), 0), codec.class.name
    end
    hint = TokenArithmeticHint.new(
      token_count: 0,
      alphabet_size: 4,
      distribution: ConstantDistribution.new(1.0)
    )
    assert_equal "".b, TokenArithmeticCodec.new.encode("".b, hint)
    assert_equal "".b, TokenArithmeticCodec.new.decode("".b, hint)
  end

  def test_prefix_codecs_roundtrip_and_compression
    single = "A" * 1000
    [HuffmanCodec.new, ShannonFanoCodec.new].each do |codec|
      encoded = encode_bytes(codec, single)
      assert_operator encoded.bytesize, :<, single.bytesize
      assert_equal single, decode_bytes(codec, encoded, single.bytesize)
      assert_equal TEXT, round_trip(codec, TEXT)
      assert_operator encode_bytes(codec, TEXT).bytesize, :<, TEXT.bytesize
      all_bytes = (0..255).map(&:chr).join.b * 3
      assert_equal all_bytes, round_trip(codec, all_bytes)
      skewed = "\x00".b * 3000
      30.times { |index| skewed.setbyte(index * 97, (index % 5) + 1) }
      assert_equal skewed, round_trip(codec, skewed)
    end

    canonical = CanonicalHuffmanCodec.new
    all_bytes = (0..255).map(&:chr).join.b
    ["".b, "\x2a".b, TEXT, all_bytes, all_bytes * 3].each do |data|
      assert_equal data, round_trip(canonical, data)
    end
    repeated = "z" * 4000
    encoded = encode_bytes(canonical, repeated)
    assert_operator encoded.bytesize, :<, repeated.bytesize / 5
    assert_equal repeated, decode_bytes(canonical, encoded, repeated.bytesize)

    adaptive = AdaptiveHuffmanCodec.new
    adaptive_input = "A" * 400
    8.times { |index| adaptive_input.setbyte(index * 47, "B".ord + (index % 3)) }
    adaptive_encoded = encode_bytes(adaptive, adaptive_input)
    assert_operator adaptive_encoded.bytesize, :<, adaptive_input.bytesize / 2
    assert_equal adaptive_input, decode_bytes(adaptive, adaptive_encoded, adaptive_input.bytesize)
    assert_equal "".b, round_trip(adaptive, "".b)
  end

  def test_canonical_huffman_table_api_and_errors
    table = CanonicalHuffman.build([1, 2, 3], [5, 1, 1], 16)
    assert_equal 3, table.length
    assert_equal 3, table.symbol_count
    assert_operator table.code_length(1), :<=, table.code_length(2)
    assert_equal table.code_length(2), table.code_length(3)
    assert_operator table.maximum_length, :<=, 16
    assert_equal 3, table.symbols.length
    assert_equal 3, table.lengths.length
    assert_equal 3, table.codes.length
    assert_equal table.symbols[0], table.symbol_at(0)
    assert_equal table.lengths[0], table.length_at(0)
    output = ByteArrayBitOutputStream.new
    table.write_symbol(output, 2)
    output.flush_bits
    assert_equal 2, table.read_symbol(ByteArrayBitInputStream.new(output.to_bytes))
    assert_raises(InvalidArgumentError) { table.code_length(99) }
    assert_raises(InvalidArgumentError) { table.write_symbol(output, 99) }
    assert_raises(IndexOutOfBoundsError) { table.symbol_at(9) }
    assert_raises(IndexOutOfBoundsError) { table.length_at(-1) }

    single = CanonicalHuffman.from_code_lengths([0], [1])
    assert_raises(InvalidArgumentError) do
      single.read_symbol(ByteArrayBitInputStream.new("\x80".b))
    end

    assert_raises(InvalidArgumentError) { CanonicalHuffman.build([], [], 16) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.build([1, 2], [1, 1, 1], 16) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.build([1], [1], 0) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.build([1], [1], 63) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.build([1], [0], 16) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.build([1, 1], [1, 1], 16) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.from_code_lengths([], []) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.from_code_lengths([1, 2], [1]) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.from_code_lengths([1, 2], [0, 1]) }
    assert_raises(InvalidArgumentError) { CanonicalHuffman.from_code_lengths([1, 2], [1, 63]) }
    assert_raises(InvalidArgumentError) do
      CanonicalHuffman.from_code_lengths([1, 2, 3], [1, 1, 1])
    end

    data = Array.new(512) { |index| (index * 37 + 11) & 0xFF }.pack("C*")
    assert_equal data, round_trip(CanonicalHuffmanCodec.new, data)
  end

  def test_prefix_support_validation_and_deep_tree
    output = ByteArrayBitOutputStream.new
    assert_raises(InvalidArgumentError) do
      PrefixCodecSupport.encode_payload(output, "x".b, nil)
    end
    assert_raises(InvalidArgumentError) do
      PrefixCodecSupport.encode_payload(output, "B".b, PrefixNode.leaf("A".ord, 1))
    end
    assert_same PrefixNode, Node
    deep = PrefixNode.leaf(0, 1)
    257.times do |index|
      deep = PrefixNode.internal(deep, PrefixNode.leaf((index % 255) + 1, 1))
    end
    assert_raises(InvalidArgumentError) do
      PrefixCodecSupport.encode_payload(output, "\x00".b, deep)
    end
    node = PrefixNode.internal(PrefixNode.leaf("a".ord, 2), PrefixNode.leaf("b".ord, 1))
    refute node.is_leaf?
    assert_equal 3, node.weight
    assert_equal "a".ord, node.min_symbol
    assert node.left && node.right
  end

  def test_hint_errors_and_buffering_markers
    [
      [HuffmanCodec.new, "HuffmanCodec"],
      [ShannonFanoCodec.new, "ShannonFanoCodec"],
      [CanonicalHuffmanCodec.new, "Canonical Huffman"]
    ].each do |codec, _name|
      assert_kind_of BufferingBitStreamCodec, codec
      assert codec.buffering?
      [nil, -1].each do |hint|
        assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, hint) }
        assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, hint) }
      end
      assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, 1 << 31) }
    end

    refute_kind_of BufferingBitStreamCodec, AdaptiveHuffmanCodec.new
    refute AdaptiveHuffmanCodec.new.buffering?
    adaptive = AdaptiveHuffmanCodec.new
    [nil, -1].each do |hint|
      assert_raises(InvalidArgumentError) { encode_bytes(adaptive, "".b, hint) }
      assert_raises(InvalidArgumentError) { decode_bytes(adaptive, "".b, hint) }
    end
  end

  def test_tunstall_roundtrip_options_and_errors
    single = "A" * 2000
    encoded = encode_bytes(TunstallCodec.new(code_bits: 8), single)
    assert_operator encoded.bytesize, :<, single.bytesize
    assert_equal single, decode_bytes(TunstallCodec.new, encoded, single.bytesize)

    text = "Data compression primitives: Tunstall coding builds a phrase dictionary. ".b
    [8, 9, 10].each do |code_bits|
      codec = TunstallCodec.new(code_bits: code_bits)
      assert_equal code_bits, codec.code_bits
      assert_equal text, round_trip(codec, text)
    end

    all_bytes = (0..255).map(&:chr).join.b * 2
    assert_equal all_bytes, round_trip(TunstallCodec.new(code_bits: 8), all_bytes)
    assert_equal "".b, round_trip(TunstallCodec.new, "".b)
    assert_kind_of BufferingBitStreamCodec, TunstallCodec.new

    assert_raises(InvalidArgumentError) { TunstallCodec.new(code_bits: 0) }
    assert_raises(InvalidArgumentError) { TunstallCodec.new(code_bits: 17) }
    assert_raises(InvalidArgumentError) do
      encode_bytes(TunstallCodec.new(code_bits: 1), [0, 1, 2, 3].pack("C*"), 4)
    end
    [nil, -1].each do |hint|
      assert_raises(InvalidArgumentError) { encode_bytes(TunstallCodec.new, "".b, hint) }
      assert_raises(InvalidArgumentError) { decode_bytes(TunstallCodec.new, "".b, hint) }
    end
    assert_raises(InvalidArgumentError) { encode_bytes(TunstallCodec.new, "".b, 1 << 31) }
    assert_raises(Error) { decode_bytes(TunstallCodec.new, "\x01".b, 1) }
    assert_raises(InvalidArgumentError) { decode_bytes(TunstallCodec.new, "\x00\x00\x00\x00".b, 1) }
    assert_raises(InvalidArgumentError) { decode_bytes(TunstallCodec.new, "\x08\x00\x00".b, 1) }
  end

  def test_arithmetic_and_range_roundtrip_and_errors
    inputs = [
      "Hello, arithmetic coding!".b,
      "a" * 68,
      "abracadabra abracadabra abracadabra".b,
      (0..255).map(&:chr).join.b * 2,
      Array.new(500) { |index| (index * 31 + 7) & 0xFF }.pack("C*")
    ]
    [ArithmeticCodec.new, RangeCodec.new].each do |codec|
      inputs.each { |data| assert_equal data, round_trip(codec, data) }
      assert_equal "".b, round_trip(codec, "".b)
      [nil, -1].each do |hint|
        assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, hint) }
        assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, hint) }
      end
      assert_raises(Error) { decode_bytes(codec, "".b, 1) }
    end

    skewed = "A" * 4000
    20.times { |index| skewed.setbyte(index * 199, "B".ord + (index % 3)) }
    [ArithmeticCodec.new, RangeCodec.new].each do |codec|
      encoded = encode_bytes(codec, skewed)
      assert_operator encoded.bytesize, :<, skewed.bytesize / 5
      assert_equal skewed, decode_bytes(codec, encoded, skewed.bytesize)
    end
    assert_equal "\x00".b * 2000, round_trip(ArithmeticCodec.new, "\x00".b * 2000)
    assert_equal "\x07".b * 5000, round_trip(RangeCodec.new, "\x07".b * 5000)
    refute_kind_of BufferingBitStreamCodec, RangeCodec.new
  end

  def test_ans_and_interleaved_roundtrip_and_malformed
    inputs = [
      "".b,
      "\x00".b,
      "Hello, range and ANS coding!".b,
      "abracadabra abracadabra abracadabra".b,
      (0..255).map(&:chr).join.b * 2,
      Array.new(600) { |index| (index * 17 + 3) & 0xFF }.pack("C*")
    ]
    codecs = [
      AnsCodec.new,
      InterleavedAnsCodec.new,
      InterleavedAnsCodec.new(lanes: 1),
      InterleavedAnsCodec.new(lanes: 4),
      InterleavedAnsCodec.new(lanes: 8)
    ]
    assert_equal 2, codecs[1].lanes
    codecs.each do |codec|
      inputs.each { |data| assert_equal data, round_trip(codec, data), codec.class.name }
      assert_kind_of BufferingBitStreamCodec, codec
    end

    long_zero = "\x00".b * 5000
    ans_encoded = encode_bytes(AnsCodec.new, long_zero)
    assert_operator ans_encoded.bytesize, :<, 20
    assert_equal long_zero, decode_bytes(AnsCodec.new, ans_encoded, long_zero.bytesize)

    skewed = (0..255).map(&:chr).join.b + ("a" * 3100)
    assert_equal skewed, round_trip(AnsCodec.new, skewed)
    assert_equal skewed, round_trip(InterleavedAnsCodec.new, skewed)

    assert_raises(InvalidArgumentError) { InterleavedAnsCodec.new(lanes: 0) }
    assert_raises(InvalidArgumentError) { InterleavedAnsCodec.new(lanes: 9) }
    [AnsCodec.new, InterleavedAnsCodec.new].each do |codec|
      [nil, -1].each do |hint|
        assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, hint) }
        assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, hint) }
      end
      assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, 1 << 31) }
      ["".b, "\x00".b, "\x00\x01\x41".b].each do |malformed|
        assert_raises(Error) { decode_bytes(codec, malformed, 1) }
      end
      [
        "\x00\x00".b,
        "\x01\x01".b,
        [0, 1, 65, 0, 0].pack("C*"),
        [0, 1, 65, 0x10, 1].pack("C*"),
        [0, 1, 65, 0, 1].pack("C*"),
        [0, 1, 65, 0x10, 0].pack("C*") + ("\x00".b * 8)
      ].each do |malformed|
        assert_raises(InvalidArgumentError) { decode_bytes(codec, malformed, 1) }
      end
      sample = "hello hello hello".b
      encoded = encode_bytes(codec, sample)
      assert_raises(Error) { decode_bytes(codec, encoded[0...-1], sample.bytesize) }
    end
  end

  def test_tans_modes_and_validation
    skewed = Array.new(600) do |index|
      index % 7 == 0 ? 3 : (index % 97 == 0 ? 11 : 0)
    end.pack("C*")
    uniform = Array.new(512) { |index| index & 0xFF }.pack("C*")
    samples = ["".b, "\x2a".b, "\x07\x07\x07\x07".b, skewed, uniform,
               (0..255).map(&:chr).join.b]
    [:fast, :contiguous, SpreadMode::FAST, SpreadMode::CONTIGUOUS].each do |mode|
      codec = TansCodec.new(spread_mode: mode)
      assert_equal (mode == :fast || mode == SpreadMode::FAST ? :fast : :contiguous),
                   codec.spread_mode
      assert_same SpreadMode, TansCodec::SpreadMode
      assert_same SpreadMode, TansSpreadMode
      assert_kind_of BufferingBitStreamCodec, codec
      samples.each { |data| assert_equal data, round_trip(codec, data) }
    end

    repeated = "A" * 3000
    encoded = encode_bytes(TansCodec.new, repeated)
    assert_operator encoded.bytesize, :<, repeated.bytesize / 5
    assert_equal repeated, decode_bytes(TansCodec.new, encoded, repeated.bytesize)

    assert_raises(InvalidArgumentError) { TansCodec.new(spread_mode: nil) }
    codec = TansCodec.new
    [nil, -1].each do |hint|
      assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, hint) }
      assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, hint) }
    end
    assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, 1 << 31) }
    stream = encode_bytes(codec, "tabled ANS streaming test input".b, 31)
    assert_raises(Error) { decode_bytes(codec, stream[0...1], 31) }
    corrupted = stream.dup
    corrupted.setbyte(0, 0x7F)
    corrupted.setbyte(1, 0xFF)
    assert_raises(InvalidArgumentError) { decode_bytes(codec, corrupted, 31) }
    assert_raises(Error) { decode_bytes(codec, [0, 1, 65, 0x10, 0].pack("C*"), 1) }
    [
      [0, 2, 0, 8, 0, 0, 8, 0],
      [0, 1, 65, 0x10, 1],
      [0, 1, 65, 0, 1]
    ].each do |malformed|
      assert_raises(InvalidArgumentError) do
        decode_bytes(codec, malformed.pack("C*"), 1)
      end
    end
  end

  def test_contextual_codecs_roundtrip_and_compression
    pattern = Array.new(300) { |index| (index * 17 + 3) & 0xFF }.pack("C*")
    skewed = "a" * 500
    20.times do |index|
      skewed.setbyte(index * 23, "b".ord + (index % 4))
    end
    inputs = [
      "Contextual coding: CABAC, BWT, ACB, DMC, CTW and PPM!".b,
      "abracadabra abracadabra abracadabra".b,
      "".b,
      "\x2a".b,
      (0..255).map(&:chr).join.b,
      pattern,
      skewed
    ]
    [
      AcbCodec.new,
      CabacCodec.new,
      DmcCodec.new,
      PpmCodec.new,
      NgramCodec.new,
      NgramCodec.new(order: 2)
    ].each do |codec|
      inputs.each { |data| assert_equal data, round_trip(codec, data), codec.class.name }
    end

    [4, 8].each do |depth|
      ctw_codec = CtwCodec.new(depth: depth)
      assert_equal depth, ctw_codec.depth
      inputs.each do |data|
        encoded = encode_bytes(ctw_codec, data)
        assert_equal data, decode_bytes(CtwCodec.new, encoded, data.bytesize)
      end
    end

    assert_equal 2, NgramCodec.new(order: 2).order
    assert_equal 4, NgramCodec.new.order

    cabac_input = "A" * 1500
    10.times { |index| cabac_input.setbyte(index * 137, "B".ord + (index % 3)) }
    cabac_encoded = encode_bytes(CabacCodec.new, cabac_input)
    assert_operator cabac_encoded.bytesize, :<, cabac_input.bytesize / 2

    assert_operator encode_bytes(AcbCodec.new, "x" * 1500, 1500).bytesize, :<, 750
    assert_operator encode_bytes(DmcCodec.new, "z" * 5000, 5000).bytesize, :<, 2500

    ppm_text = (
      "Data compression primitives: prediction by partial matching. " \
      "Prediction by partial matching uses contexts. " \
      "Contexts up to order five with escape method C. "
    ).b
    assert_operator encode_bytes(PpmCodec.new, ppm_text).bytesize, :<, ppm_text.bytesize
    assert_operator encode_bytes(CtwCodec.new(depth: 8), "m" * 1200, 1200).bytesize, :<, 600
    assert_operator encode_bytes(NgramCodec.new(order: 4), "z" * 1500, 1500).bytesize, :<, 750
  end

  def test_contextual_codec_validation_and_malformed
    assert_raises(InvalidArgumentError) { CtwCodec.new(depth: 0) }
    assert_raises(InvalidArgumentError) { CtwCodec.new(depth: 13) }
    assert_raises(InvalidArgumentError) { NgramCodec.new(order: 0) }
    assert_raises(InvalidArgumentError) { NgramCodec.new(order: 7) }

    [AcbCodec.new, CabacCodec.new, DmcCodec.new, CtwCodec.new, PpmCodec.new,
     NgramCodec.new].each do |codec|
      [nil, -1].each do |hint|
        assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, hint) }
        assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, hint) }
      end
    end

    assert_raises(InvalidArgumentError) { decode_bytes(AcbCodec.new, "\x80".b, 1) }
    assert_raises(InvalidArgumentError) { decode_bytes(CtwCodec.new, "\x00".b, 1) }
    assert_raises(InvalidArgumentError) { decode_bytes(CtwCodec.new, "\x0d".b, 1) }
    assert_raises(InvalidArgumentError) { decode_bytes(NgramCodec.new, "\x00".b, 0) }
    assert_raises(InvalidArgumentError) { decode_bytes(NgramCodec.new, "\x07".b, 0) }
    assert_raises(Error) { decode_bytes(CabacCodec.new, "".b, 1) }
    assert_raises(Error) { decode_bytes(DmcCodec.new, "".b, 1) }
    assert_raises(Error) { decode_bytes(PpmCodec.new, "".b, 0) }
    assert_raises(Error) { decode_bytes(NgramCodec.new, "\x04".b, 0) }
  end

  def test_burrows_wheeler_vectors_roundtrip_and_errors
    result = BurrowsWheelerCodec.forward("banana".b)
    assert_kind_of BwtResult, result
    assert_kind_of BurrowsWheelerResult, result
    assert_kind_of BurrowsWheelerCodec::Result, result
    assert_equal "nnbaaa".b, result.last_column
    assert_equal 3, result.primary_index
    assert_equal "banana".b, BurrowsWheelerCodec.inverse(result.last_column, result.primary_index)
    assert_equal "".b, BurrowsWheelerCodec.inverse("".b, 99)
    assert_raises(InvalidArgumentError) { BurrowsWheelerCodec.inverse("abc".b, 3) }
    assert_raises(InvalidArgumentError) { BurrowsWheelerCodec.inverse("abc".b, -1) }
    assert_raises(InvalidArgumentError) { BurrowsWheelerCodec.forward(nil) }
    assert_raises(InvalidArgumentError) { BurrowsWheelerCodec.inverse(nil, 0) }

    codec = BurrowsWheelerCodec.new
    assert_kind_of BufferingBitStreamCodec, codec
    ["".b, "\x2a".b, TEXT, (0..255).map(&:chr).join.b, "a" * 200, "banana".b].each do |data|
      assert_equal data, round_trip(codec, data)
    end
    [nil, -1].each do |hint|
      assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, hint) }
      assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, hint) }
    end
    assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, 1 << 31) }
    assert_raises(InvalidArgumentError) { decode_bytes(codec, "".b, 1 << 31) }
  end

  def test_token_arithmetic_models_and_errors
    tokens = [0, 1, 2, 3, 3, 3, 2, 0, 1, 3, 3, 0].pack("C*")
    assert_same DCP::Hint, TokenArithmeticHint
    assert_same TokenArithmeticHint, TokenArithmeticCodec::Hint
    assert TokenDistribution === UniformDistribution.new
    codec = TokenArithmeticCodec.new

    uniform_rows = Array.new(tokens.bytesize) { [0.25] * 4 }
    uniform_hint = TokenArithmeticHint.new(
      token_count: tokens.bytesize,
      alphabet_size: 4,
      distribution: TableDistribution.new(uniform_rows)
    )
    assert_equal tokens.bytesize, uniform_hint.token_count
    assert_equal 4, uniform_hint.alphabet_size
    uniform_encoded = codec.encode(tokens, uniform_hint)
    assert_equal tokens, codec.decode(uniform_encoded, uniform_hint)

    skewed_rows = Array.new(tokens.bytesize) { [0.05, 0.05, 0.2, 0.7] }
    skewed_hint = TokenArithmeticHint.new(
      tokens.bytesize, 4, TableDistribution.new(skewed_rows)
    )
    skewed_encoded = codec.encode(tokens, skewed_hint)
    assert_equal tokens, codec.decode(skewed_encoded, skewed_hint)

    adaptive_tokens = [2, 0, 1, 2].pack("C*")
    adaptive_rows = [
      [0.0, 0.0, 1.0],
      [0.8, 0.2, 0.0],
      [0.1, 0.9, 0.0],
      [0.0, 0.0, 1.0]
    ]
    adaptive_hint = TokenArithmeticHint.new(
      token_count: 4,
      alphabet_size: 3,
      distribution: TableDistribution.new(adaptive_rows)
    )
    adaptive_encoded = codec.encode(adaptive_tokens, adaptive_hint)
    assert_equal adaptive_tokens, codec.decode(adaptive_encoded, adaptive_hint)

    single = [0, 0, 0, 0].pack("C*")
    single_hint = TokenArithmeticHint.new(
      token_count: single.bytesize,
      alphabet_size: 1,
      distribution: ConstantDistribution.new(1.0)
    )
    single_encoded = codec.encode(single, single_hint)
    assert_equal single, codec.decode(single_encoded, single_hint)
    empty_hint = TokenArithmeticHint.new(
      token_count: 0,
      alphabet_size: 4,
      distribution: ConstantDistribution.new(1.0)
    )
    assert_equal "".b, codec.encode("".b, empty_hint)
    assert_equal "".b, codec.decode("".b, empty_hint)

    assert_raises(InvalidArgumentError) do
      TokenArithmeticHint.new(token_count: -1, alphabet_size: 4,
                              distribution: ConstantDistribution.new(1.0))
    end
    assert_raises(InvalidArgumentError) do
      TokenArithmeticHint.new(token_count: 1, alphabet_size: 0,
                              distribution: ConstantDistribution.new(1.0))
    end
    assert_raises(InvalidArgumentError) do
      TokenArithmeticHint.new(token_count: 1, alphabet_size: 257,
                              distribution: ConstantDistribution.new(1.0))
    end
    assert_raises(InvalidArgumentError) do
      TokenArithmeticHint.new(token_count: 1, alphabet_size: 4, distribution: nil)
    end
    assert_raises(InvalidArgumentError) do
      codec.encode("\x00\x01".b, TokenArithmeticHint.new(
        token_count: 2, alphabet_size: 2,
        distribution: ConstantDistribution.new(0.0)
      ))
    end
    assert_raises(InvalidArgumentError) do
      codec.encode("\x00\x01".b, TokenArithmeticHint.new(
        token_count: 2, alphabet_size: 2,
        distribution: TableDistribution.new([[1.0, 0.0], [1.0, 0.0]])
      ))
    end
    assert_raises(InvalidArgumentError) do
      codec.encode("\x00\x01".b, TokenArithmeticHint.new(
        token_count: 2, alphabet_size: 2,
        distribution: TableDistribution.new([[Float::NAN, 0.0], [1.0, 0.0]])
      ))
    end
    assert_raises(InvalidArgumentError) do
      codec.encode("\x00\x01".b, TokenArithmeticHint.new(
        token_count: 2, alphabet_size: 2,
        distribution: TableDistribution.new([[Float::INFINITY, 0.0], [1.0, 0.0]])
      ))
    end
    assert_raises(InvalidArgumentError) do
      codec.encode("\x05".b, TokenArithmeticHint.new(
        token_count: 1, alphabet_size: 4,
        distribution: UniformDistribution.new
      ))
    end
    valid_hint = TokenArithmeticHint.new(
      token_count: 2, alphabet_size: 2,
      distribution: TableDistribution.new([[0.5, 0.5], [0.5, 0.5]])
    )
    encoded = codec.encode("\x00\x01".b, valid_hint)
    assert_raises(Error) { codec.decode(encoded[0...1], valid_hint) }
    assert_raises(InvalidArgumentError) do
      codec.encode_to(nil, ByteArrayBitInputStream.new("".b),
                      TokenArithmeticHint.new(token_count: 0, alphabet_size: 1,
                                              distribution: UniformDistribution.new))
    end
    assert_raises(InvalidArgumentError) do
      codec.encode_to(ByteArrayBitOutputStream.new, nil,
                      TokenArithmeticHint.new(token_count: 0, alphabet_size: 1,
                                              distribution: UniformDistribution.new))
    end
    assert_raises(InvalidArgumentError) do
      codec.encode_to(ByteArrayBitOutputStream.new,
                      ByteArrayBitInputStream.new("".b), nil)
    end
    assert_raises(InvalidArgumentError) { codec.encode("\x00".b, nil) }
  end

  def test_buffering_markers_and_long_hint_contract
    buffering = [
      AnsCodec.new,
      BurrowsWheelerCodec.new,
      CanonicalHuffmanCodec.new,
      HuffmanCodec.new,
      InterleavedAnsCodec.new,
      ShannonFanoCodec.new,
      TansCodec.new,
      TunstallCodec.new
    ]
    buffering.each do |codec|
      assert_kind_of BufferingBitStreamCodec, codec, codec.class.name
      assert codec.buffering?
      assert_raises(InvalidArgumentError) { encode_bytes(codec, "".b, 1 << 31) }
    end

    streaming = [
      AdaptiveHuffmanCodec.new,
      AcbCodec.new,
      ArithmeticCodec.new,
      CabacCodec.new,
      CtwCodec.new,
      DmcCodec.new,
      NgramCodec.new,
      PpmCodec.new,
      RangeCodec.new
    ]
    streaming.each do |codec|
      refute_kind_of BufferingBitStreamCodec, codec, codec.class.name
      refute codec.buffering?
    end

    assert_equal 5, BitStreamCodecSupport.checked_int_length(5, "Test")
    [nil, -1, 1 << 31].each do |bad|
      assert_raises(InvalidArgumentError) do
        BitStreamCodecSupport.checked_int_length(bad, "Test")
      end
    end
  end

  def test_convenience_encode_decode_helpers
    [HuffmanCodec.new, CanonicalHuffmanCodec.new, AnsCodec.new,
     BurrowsWheelerCodec.new].each do |codec|
      encoded = codec.encode(SAMPLE)
      assert_equal SAMPLE, codec.decode(encoded, SAMPLE.bytesize)
      partial = codec.encode(SAMPLE, 5)
      assert_equal SAMPLE[0, 5], codec.decode(partial, 5)
    end
    assert_raises(InvalidArgumentError) do
      HuffmanCodec.new.decode(HuffmanCodec.new.encode(SAMPLE), nil)
    end
  end

  def test_prefix_node_and_helpers_imports
    node = PrefixNode.internal(PrefixNode.leaf("a".ord, 2), PrefixNode.leaf("b".ord, 1))
    refute node.is_leaf?
    assert_equal 3, node.weight
    assert_equal "a".ord, node.min_symbol
    assert_same PrefixNode, PrefixCodecSupport::Node
    assert_same BwtResult, BurrowsWheelerCodec::Result
    output = ByteArrayBitOutputStream.new
    output.write_bit(Bit::TRUE)
    output.write_bit(Bit::FALSE)
    output.flush_bits
    assert_equal "\x80".b, output.to_bytes
    stream_check = ByteArrayBitInputStream.new("\x80".b)
    assert stream_check.read_bit.true?
    stream_out = ByteArrayBitOutputStream.new
    stream_out.write_bit(Bit::TRUE)
    stream_out.flush_bits
    assert_kind_of ByteArrayBitOutputStream, stream_out
  end
end



