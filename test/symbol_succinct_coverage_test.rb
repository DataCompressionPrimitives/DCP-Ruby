# frozen_string_literal: true

require_relative "test_helper"

class SymbolSuccinctCoverageTest < Minitest::Test
  include DCP

  class SampleSymbol < SymbolValue
    def write_to(_bit_output_stream)
      nil
    end
  end

  class BoolBitInput
    def initialize(bits)
      @bits = bits
      @index = 0
    end

    def read_bit
      value = @bits[@index]
      @index += 1
      value
    end
  end

  class CamelTable
    def initialize(symbols, lengths = nil)
      @symbols = symbols
      @lengths = lengths || Array.new(symbols.length, 8)
    end

    def symbolCount
      @symbols.length
    end

    def symbolAt(index)
      @symbols[index]
    end

    def lengthAt(index)
      @lengths[index]
    end

    def writeSymbol(output, symbol)
      DCP::BitStreamCodecSupport.write_unsigned(output, symbol & 0xFF, 8)
    end

    def readSymbol(input)
      DCP::BitStreamCodecSupport.read_unsigned(input, 8)
    end
  end

  class FakeHuffman
    def self.build(symbols, _weights, _maximum = nil)
      CamelTable.new(symbols)
    end

    def self.from_code_lengths(symbols, lengths)
      CamelTable.new(symbols, lengths)
    end
  end

  class FakeHuffmanSubclass < SymbolSequenceCodec
    def canonical_huffman_class
      FakeHuffman
    end
  end

  def codec(factory = ->(key) { SampleSymbol.new(key) }, key = nil)
    SymbolSequenceCodec.new(factory, key)
  end

  def out_stream
    ByteArrayBitOutputStream.new
  end

  def test_fallback_huffman_table_api_and_validation
    fh = SymbolSequenceCodec::FallbackHuffman
    table = fh.build([2, 1], [2, 3], 62)
    assert_equal 2, table.symbol_count
    assert_equal table.symbols[0], table.symbol_at(0)
    assert_equal table.lengths[0], table.length_at(0)
    assert_equal table.lengths[0], table.code_length(table.symbols[0])
    assert_raises(InvalidArgumentError) { table.code_length(99) }
    assert_raises(InvalidArgumentError) { table.write_symbol(out_stream, 99) }

    assert_raises(InvalidArgumentError) { fh.build(nil, [1]) }
    assert_raises(InvalidArgumentError) { fh.build([1], nil) }
    assert_raises(InvalidArgumentError) { fh.build([], []) }
    assert_raises(InvalidArgumentError) { fh.build([1], [1, 2]) }
    assert_raises(InvalidArgumentError) { fh.build([1], [1], 0) }
    assert_raises(InvalidArgumentError) { fh.build([1], [1], 63) }
    assert_raises(InvalidArgumentError) { fh.build([1], [0]) }
    assert_raises(InvalidArgumentError) { fh.build([1, 1], [1, 1]) }
    assert_raises(InvalidArgumentError) { fh.build([1, 2, 3], [1, 1, 1], 1) }

    assert_raises(InvalidArgumentError) { fh.from_code_lengths(nil, [1]) }
    assert_raises(InvalidArgumentError) { fh.from_code_lengths([1], nil) }
    assert_raises(InvalidArgumentError) { fh.from_code_lengths([], []) }
    assert_raises(InvalidArgumentError) { fh.from_code_lengths([1, 2], [1]) }
    assert_raises(InvalidArgumentError) { fh.from_code_lengths([1], [0]) }
    assert_raises(InvalidArgumentError) { fh.from_code_lengths([1], [63]) }
    assert_equal 2, fh.from_code_lengths([1, 2], [2, 1]).symbol_count

    assert_raises(InvalidArgumentError) do
      fh.send(:build_from_lengths, [1], [0], 62)
    end
    assert_raises(InvalidArgumentError) do
      fh.send(:build_from_lengths, [1, 2, 3], [1, 1, 1], 62)
    end
    assert_raises(InvalidArgumentError) do
      fh.send(:build_from_lengths, [1, 2, 3], [1, 1, 62], 62)
    end
    assert_raises(InvalidArgumentError) do
      fh.send(:build_from_lengths, [1, 2], [2, 1], 62)
    end
  end

  def test_fallback_huffman_read_symbol_variants_and_assign_lengths
    fh = SymbolSequenceCodec::FallbackHuffman
    single = fh.from_code_lengths([7], [1])
    assert_equal 7, single.read_symbol(BoolBitInput.new([false]))
    assert_equal 7, single.read_symbol(BoolBitInput.new([Bit::FALSE]))
    assert_raises(InvalidArgumentError) do
      single.read_symbol(BoolBitInput.new([true]))
    end
    assert_raises(InvalidArgumentError) do
      single.read_symbol(BoolBitInput.new([Bit::TRUE]))
    end

    fh.send(:assign_lengths, nil, [], {})
    leaf = fh::Node.new
    leaf.symbol = 5
    tree_node = fh::TreeNode.new(1, 5, leaf, nil, nil)
    assert_raises(InvalidStateError) do
      fh.send(:assign_lengths, tree_node, [], {})
    end
  end

  def test_fallback_huffman_heap_operations
    fh = SymbolSequenceCodec::FallbackHuffman
    node = fh::Node.new

    entry = lambda do |weight, minimum|
      fh::TreeNode.new(weight, minimum, node, nil, nil)
    end

    heap = [entry.call(10, 10)]
    fh.send(:heap_push, heap, entry.call(1, 1))
    fh.send(:heap_push, heap, entry.call(20, 20))
    assert_equal 3, heap.length

    assert_operator fh.send(:heap_compare, entry.call(1, 5), entry.call(1, 3)), :>, 0
    assert_operator fh.send(:heap_compare, entry.call(1, 3), entry.call(2, 9)), :<, 0

    left_pop = fh.send(
      :heap_pop,
      [entry.call(1, 1), entry.call(2, 2), entry.call(5, 5), entry.call(4, 4)]
    )
    assert_equal 1, left_pop.weight

    right_pop = fh.send(
      :heap_pop,
      [entry.call(1, 1), entry.call(5, 5), entry.call(2, 2), entry.call(4, 4)]
    )
    assert_equal 1, right_pop.weight

    single = fh.send(:heap_pop, [entry.call(3, 3), entry.call(4, 4)])
    assert_equal 3, single.weight
  end

  def test_symbol_sequence_codec_factory_and_key_class_symbol_forms
    class_codec = SymbolSequenceCodec.new(SampleSymbol)
    output = out_stream
    class_codec.write_to(output, [SampleSymbol.new(3), SampleSymbol.new(1)])
    decoded = class_codec.read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal [3, 1], decoded.map(&:index_value)

    symbol_key_codec = SymbolSequenceCodec.new(SampleSymbol, :key)
    output = out_stream
    symbol_key_codec.write_to(output, [SampleSymbol.new(4), SampleSymbol.new(2)])
    decoded = symbol_key_codec.read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal [2, 4].sort, decoded.map(&:index_value).sort

    assert_raises(InvalidArgumentError) { SymbolSequenceCodec.new(Object.new) }
  end

  def test_symbol_sequence_codec_validation_and_signed_keys
    c = codec
    output = out_stream
    assert_raises(InvalidArgumentError) { c.write_to(nil, []) }
    assert_raises(InvalidArgumentError) { c.write_to(output, 123) }
    bad_key = Struct.new(:key).new("x")
    assert_raises(InvalidArgumentError) { c.write_to(output, [bad_key]) }
    assert_raises(InvalidArgumentError) { c.read_from(nil) }

    bad_factory = SymbolSequenceCodec.new(->(_key) { nil })
    encoded = out_stream
    c.write_to(encoded, [SampleSymbol.new(1)])
    assert_raises(InvalidArgumentError) do
      bad_factory.read_from(ByteArrayBitInputStream.new(encoded.to_bytes))
    end

    assert_equal(-1, c.send(:signed_32, 0xFFFFFFFF))
    assert_equal(-(1 << 31), c.send(:signed_32, 1 << 31))
    assert_equal 5, c.send(:signed_32, 5)

    old_max = SymbolSequenceCodec::MAXIMUM_COUNT
    SymbolSequenceCodec.send(:remove_const, :MAXIMUM_COUNT)
    SymbolSequenceCodec.const_set(:MAXIMUM_COUNT, 1)
    begin
      assert_raises(InvalidArgumentError) do
        c.write_to(out_stream, [SampleSymbol.new(1), SampleSymbol.new(1)])
      end
    ensure
      SymbolSequenceCodec.send(:remove_const, :MAXIMUM_COUNT)
      SymbolSequenceCodec.const_set(:MAXIMUM_COUNT, old_max)
    end
  end

  def test_symbol_sequence_codec_read_from_range_errors
    c = codec
    count_too_large = out_stream
    BitStreamCodecSupport.write_unsigned(count_too_large, 1 << 31, 32)
    assert_raises(InvalidArgumentError) do
      c.read_from(ByteArrayBitInputStream.new(count_too_large.to_bytes))
    end

    alphabet_zero = out_stream
    BitStreamCodecSupport.write_unsigned(alphabet_zero, 1, 32)
    BitStreamCodecSupport.write_unsigned(alphabet_zero, 0, 32)
    assert_raises(InvalidArgumentError) do
      c.read_from(ByteArrayBitInputStream.new(alphabet_zero.to_bytes))
    end

    alphabet_large = out_stream
    BitStreamCodecSupport.write_unsigned(alphabet_large, 1, 32)
    BitStreamCodecSupport.write_unsigned(alphabet_large, 1 << 31, 32)
    assert_raises(InvalidArgumentError) do
      c.read_from(ByteArrayBitInputStream.new(alphabet_large.to_bytes))
    end
  end

  def test_symbol_sequence_codec_camel_case_huffman_table_paths
    c = FakeHuffmanSubclass.new(->(key) { SampleSymbol.new(key) })
    output = out_stream
    c.write_to(output, [SampleSymbol.new(2), SampleSymbol.new(5)])
    decoded = c.read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal [2, 5], decoded.map(&:index_value)
  end

  def test_symbol_sequence_codec_private_huffman_helpers
    c = codec
    table = SymbolSequenceCodec::FallbackHuffman.build([1, 2], [1, 1], 62)
    assert_equal 2, c.send(:huffman_table_symbol_count, table)
    assert_equal table.symbol_at(0), c.send(:huffman_table_symbol_at, table, 0)
    assert_equal table.length_at(0), c.send(:huffman_table_length_at, table, 0)

    camel = CamelTable.new([1, 2], [1, 2])
    assert_equal 2, c.send(:huffman_table_symbol_count, camel)
    assert_equal 1, c.send(:huffman_table_symbol_at, camel, 0)
    assert_equal 1, c.send(:huffman_table_length_at, camel, 0)

    missing = Object.new
    assert_raises(InvalidArgumentError) { c.send(:huffman_table_symbol_count, missing) }
    assert_raises(InvalidArgumentError) { c.send(:huffman_table_symbol_at, missing, 0) }
    assert_raises(InvalidArgumentError) { c.send(:huffman_table_length_at, missing, 0) }
    assert_raises(InvalidArgumentError) { c.send(:write_huffman_symbol, missing, out_stream, 1) }
    assert_raises(InvalidArgumentError) { c.send(:read_huffman_symbol, missing, nil) }

    bad_count = Object.new
    bad_count.define_singleton_method(:symbol_count) { "x" }
    assert_raises(InvalidArgumentError) { c.send(:huffman_table_symbol_count, bad_count) }

    bad_symbol = Object.new
    bad_symbol.define_singleton_method(:symbol_at) { |_index| "x" }
    assert_raises(InvalidArgumentError) { c.send(:huffman_table_symbol_at, bad_symbol, 0) }

    bad_length = Object.new
    bad_length.define_singleton_method(:length_at) { |_index| "x" }
    assert_raises(InvalidArgumentError) { c.send(:huffman_table_length_at, bad_length, 0) }

    camel_write = Object.new
    camel_write.define_singleton_method(:writeSymbol) { |_output, _symbol| :ok }
    assert_equal :ok, c.send(:write_huffman_symbol, camel_write, out_stream, 1)

    camel_read = Object.new
    camel_read.define_singleton_method(:readSymbol) { |_input| 9 }
    assert_equal 9, c.send(:read_huffman_symbol, camel_read, nil)

    no_max = Class.new do
      def self.build(symbols, weights)
        [symbols, weights]
      end
    end
    assert_equal [[1], [1]], c.send(:build_huffman_table, no_max, [1], [1])

    three_arg = Class.new do
      def self.build(symbols, weights, maximum)
        [symbols, weights, maximum]
      end
    end
    assert_equal [[1], [1], 62], c.send(:build_huffman_table, three_arg, [1], [1])

    rest_arg = Class.new do
      def self.build(*arguments)
        arguments
      end
    end
    assert_equal [[1], [1], 62], c.send(:build_huffman_table, rest_arg, [1], [1])
  end

  def test_symbol_sequence_codec_canonical_huffman_discovery_paths
    c = codec
    original = DCP::CanonicalHuffman
    DCP.send(:remove_const, :CanonicalHuffman)
    begin
      result = c.send(:canonical_huffman_class)
      assert_equal SymbolSequenceCodec::FallbackHuffman, result
    ensure
      DCP.const_set(:CanonicalHuffman, original) unless DCP.const_defined?(:CanonicalHuffman, false)
    end

  end

  def test_symbol_multiton_class_creator_empty_and_inspect
    multiton = SymbolMultiton.new(SampleSymbol)
    symbol = multiton.intern(9)
    assert_equal 9, symbol.index_value
    refute multiton.empty?
    assert_equal "#<DCP::SymbolMultiton size=1>", multiton.inspect
    assert_equal [symbol], multiton.each.to_a

    empty = SymbolMultiton.new(->(key) { SampleSymbol.new(key) })
    assert empty.empty?
    assert_raises(InvalidArgumentError) { SymbolMultiton.new(Object.new) }
    assert_raises(InvalidArgumentError) { empty.intern(nil) }
  end

  def test_symbol_iterator_validation_and_enumeration
    assert_raises(InvalidArgumentError) { SymbolIterator.new(nil, []) }
    assert_raises(InvalidArgumentError) { SymbolIterator.new(SymbolMultiton.new(->(k) { SampleSymbol.new(k) }), nil) }

    multiton = SymbolMultiton.new(->(key) { SampleSymbol.new(key) })
    iterator = multiton.iterator([1, 2])
    enum = iterator.each
    assert_instance_of Enumerator, enum
    assert_equal 1, enum.next.index_value
    assert_equal 1, iterator.next.index_value
  end

  def test_symbol_value_abstract_methods_and_inspect
    symbol = SampleSymbol.new(4)
    assert_equal "#<SymbolSuccinctCoverageTest::SampleSymbol index_value=4>", symbol.inspect
    assert_raises(NotImplementedError) { SymbolValue.read_from(nil) }
    assert_raises(NotImplementedError) { SymbolValue.allocate.write_to(nil) }
  end

  def test_string_trie_nil_and_empty_and_inspect
    trie = StringTrie.new
    assert trie.empty?
    refute trie.contains(nil)
    refute trie.starts_with(nil)
    assert_equal(-1, trie.code_for(nil))
    assert_equal(-1, trie.code_for("missing"))
    assert_equal({}, {})
    trie.insert("car")
    trie.insert("cart")
    refute trie.empty?
    assert_equal 3, trie.longest_prefix_length("xcar", 1)
    assert_equal "#<DCP::StringTrie words=[\"car\", \"cart\"]>", trie.inspect
    assert_equal %w[car cart], trie.each.to_a
    assert_raises(InvalidArgumentError) { trie.write_to(nil) }

    malformed = format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      StringTrie.read_from(MockBitInputStream.new(malformed))
    end

    write_trie = StringTrie.new
    write_trie.insert("ok")
    output = out_stream
    write_trie.write_to(output)
    decoded = StringTrie.read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert decoded.contains("ok")
  end

  def test_trie_edge_branches_and_errors
    trie = Trie.new
    refute trie.include?(nil)
    assert_equal(-1, trie.code_for(nil))
    assert_raises(InvalidArgumentError) { trie.longest_prefix_length(nil) }
    trie.insert("abc")
    assert_equal 2, trie.longest_prefix_length(["a", "b", nil, "c"])
    assert_equal 3, trie.longest_prefix_length("zabc", 1)
    assert_equal(-1, trie.code_for("abc", 2))
    assert_equal(-1, trie.code_for("abc", 9))
    assert_equal(-1, trie.code_for(["a", nil]))
    assert trie.empty? == false
    trie.clear
    assert trie.empty?
    assert_equal "#<DCP::Trie size=0>", trie.inspect

    assert_raises(InvalidArgumentError) { trie.insert([nil]) }
    refute trie.contains(nil)
    refute trie.starts_with(nil)
    assert_raises(InvalidArgumentError) { trie.contains(123) }
    assert_raises(InvalidArgumentError) { trie.starts_with(123) }
    assert_raises(InvalidArgumentError) { trie.insert(123) }
    refute trie.include?(123)

    custom = Object.new
    custom.define_singleton_method(:to_a) { ["x", "y"] }
    trie.insert(custom)
    assert_equal 1, trie.size
    assert trie.include?(custom)

    assert_raises(InvalidArgumentError) { trie.insert("ab", 1.5) }
    assert_raises(InvalidArgumentError) { trie.send(:as_sequence, 123) }
    assert_raises(InvalidArgumentError) { trie.send(:as_sequence, nil) }
    assert_nil trie.send(:find_node, ["x"], -1)
  end

  def test_symbol_table_validation_empty_enum_inspect
    table = SymbolTable.new
    assert table.empty?
    assert_equal 0, table.add("a")
    refute table.empty?
    assert_nil table.get_code(nil)
    assert_equal %w[a], table.each.to_a
    assert_equal "#<DCP::SymbolTable symbols=[\"a\"]>", table.inspect
    assert_raises(InvalidArgumentError) { table.write_to(nil) }
    assert_raises(InvalidArgumentError) { table.add(nil) }

    malformed = out_stream
    BitStreamCodecSupport.write_unsigned(malformed, 1, 32)
    BitStreamCodecSupport.write_unsigned(malformed, 1 << 31, 32)
    assert_raises(InvalidArgumentError) do
      SymbolTable.read_from(ByteArrayBitInputStream.new(malformed.to_bytes))
    end

    old_max = SymbolTable::MAXIMUM_CODE
    SymbolTable.send(:remove_const, :MAXIMUM_CODE)
    SymbolTable.const_set(:MAXIMUM_CODE, 0)
    begin
      bounded = SymbolTable.new
      bounded.add("a")
      assert_raises(InvalidArgumentError) { bounded.add("b") }
    ensure
      SymbolTable.send(:remove_const, :MAXIMUM_CODE)
      SymbolTable.const_set(:MAXIMUM_CODE, old_max)
    end
  end

  def test_rank_select_bit_vector_branch_variants
    assert_raises(InvalidArgumentError) { RankSelectBitVector.new(123) }

    custom_true = Object.new
    custom_true.define_singleton_method(:true?) { true }
    custom_false = Object.new
    custom_false.define_singleton_method(:true?) { false }
    vector = RankSelectBitVector.new(
      [Bit::TRUE, Bit::FALSE, 0, 2, custom_true, custom_false, "truthy", nil]
    )
    assert_equal 4, vector.cardinality
    assert_equal "10011010", vector.to_s
    assert_equal vector.hash, RankSelectBitVector.new(vector.to_a).hash
    assert_includes vector.inspect, "cardinality=4"
    assert_instance_of Enumerator, vector.each
    assert_equal [false], RankSelectBitVector.new([0]).each.to_a

    assert_raises(InvalidArgumentError) { vector[:x] }
    assert_raises(InvalidArgumentError) { vector.rank1("x") }
    assert_raises(InvalidArgumentError) { vector.rank0(1.2) }
  end

  def test_wavelet_tree_validation_each_range_and_inspect
    assert_raises(InvalidArgumentError) { WaveletTree.new(123) }
    assert_raises(InvalidArgumentError) { WaveletTree.new([1, "x"]) }

    tree = WaveletTree.new([0, 4, 0, 4])
    assert_equal "#<DCP::WaveletTree size=4 max_value=4>", tree.inspect
    assert_instance_of Enumerator, tree.each
    collected = []
    tree.each { |value| collected << value }
    assert_equal [0, 4, 0, 4], collected
    assert_equal 0, tree.rank(2, 4)
    assert_raises(InvalidArgumentError) { tree.range_count(1, 2) }
    assert_raises(InvalidArgumentError) { tree.quantile(0, 4, 9) }

    node_class = WaveletTree.const_get(:Node)
    nil_bits_node = node_class.new(0, 1, nil, nil, nil)
    assert_raises(InvalidStateError) { tree.send(:bits_of, nil_bits_node) }
    assert_raises(InvalidStateError) { tree.send(:required_child, nil) }
  end

  def test_compressed_query_support_errors_and_stub_targets
    tree = WaveletTree.new([0, 1, 0, 2])
    vector = RankSelectBitVector.new([true, false, true])

    assert_raises(InvalidArgumentError) { CompressedQuerySupport.range_count(tree, 0, 1) }
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.range_count({ to_a: [1] }, 0, 1, 0, 1)
    end
    assert_raises(InvalidArgumentError) { CompressedQuerySupport.quantile(tree, 0) }
    assert_raises(InvalidArgumentError) { CompressedQuerySupport.quantile({ to_a: [1] }, 0, 0, 0) }
    assert_raises(InvalidArgumentError) { CompressedQuerySupport.equality_filter(Object.new, 1) }
    assert_raises(InvalidArgumentError) { CompressedQuerySupport.contains(Object.new, 1) }

    list_only = Object.new
    list_only.define_singleton_method(:to_list) { [1, 3] }
    assert_equal 1, CompressedQuerySupport.range_count(list_only, 1, 2)

    to_a_only = Object.new
    to_a_only.define_singleton_method(:to_a) { [2, 4] }
    assert_equal 1, CompressedQuerySupport.range_count(to_a_only, 2, 3)

    assert_raises(InvalidArgumentError) { CompressedQuerySupport.range_count(Object.new, 0, 1) }
    non_iterable = Object.new
    non_iterable.define_singleton_method(:to_array) { 123 }
    assert_raises(InvalidArgumentError) { CompressedQuerySupport.range_count(non_iterable, 0, 1) }
    non_integer = Object.new
    non_integer.define_singleton_method(:to_array) { ["x"] }
    assert_raises(InvalidArgumentError) { CompressedQuerySupport.range_count(non_integer, 0, 1) }

    assert_equal [1], CompressedQuerySupport.equality_filter(tree, Bit::TRUE)
    assert_equal [1], CompressedQuerySupport.equality_filter(tree, true)
    assert_equal [0, 2], CompressedQuerySupport.equality_filter(tree, false)
    assert_equal [], CompressedQuerySupport.equality_filter(tree, "99")

    assert_equal [0, 2], CompressedQuerySupport.equality_filter(vector, Bit::TRUE)
    assert_equal [0, 2], CompressedQuerySupport.equality_filter(vector, 1)
    assert_equal [1], CompressedQuerySupport.equality_filter(vector, 0)
    assert_equal [0, 2], CompressedQuerySupport.equality_filter(vector, "truthy")
    assert_equal [1], CompressedQuerySupport.equality_filter(vector, nil)
  end
end
