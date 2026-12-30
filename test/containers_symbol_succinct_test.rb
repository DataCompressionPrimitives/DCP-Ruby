# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/dcp/entities/array"
require_relative "../lib/dcp/entities/object"
require_relative "../lib/dcp/entities/iterator"
require_relative "../lib/dcp/entities/symbol"
require_relative "../lib/dcp/entities/succinct"

class ContainersSymbolSuccinctTest < Minitest::Test
  include DCP

  LONG_MAX = (1 << 63) - 1
  LONG_MIN = -(1 << 63)
  INT_MAX = (1 << 31) - 1
  INT_MIN = -(1 << 31)

  class SampleSymbol < DCP::SymbolValue
    def write_to(_bit_output_stream)
      nil
    end
  end

  class ByteValue
    attr_reader :value

    def initialize(value = 0)
      @value = value
    end

    def read_from(bit_input_stream)
      ByteValue.new(DCP::UnsignedInteger.read_from(bit_input_stream, 8).value)
    end

    def write_to(bit_output_stream)
      DCP::UnsignedInteger.new(@value, 8).write_to(bit_output_stream)
      nil
    end

    def ==(other)
      other.is_a?(ByteValue) && @value == other.value
    end
    alias eql? ==

    def hash
      @value.hash
    end
  end

  class StubBitmap
    def initialize(values)
      @values = values.sort
    end

    def to_array
      @values.dup
    end

    def to_list
      to_array
    end

    def contains(value)
      @values.include?(value)
    end
  end

  def u(value, bits = 8)
    UnsignedInteger.new(value, bits)
  end

  def test_array_sequence_operations_and_wire_roundtrip
    array = ArrayPrimitive.new(u(0), [u(1), u(2), u(255)])
    assert_equal 3, array.size
    assert_equal 3, array.length
    refute array.empty?
    assert_equal u(2), array[1]
    assert_equal u(2), array.get(1)
    assert_equal u(255), array.get(2)
    assert_equal [u(1), u(2)], array[0..1]
    assert_equal [u(1), u(2), u(255)], array.to_a
    assert array.include?(u(2))
    assert_equal [1, 2, 255], array.values.map(&:value)
    assert_equal u(0), array.prototype

    array.append(u(4))
    array.add(u(5))
    assert_equal 5, array.length
    assert_raises(IndexOutOfBoundsError) { array[-1] }
    assert_raises(IndexOutOfBoundsError) { array[99] }
    assert_raises(InvalidArgumentError) { ArrayPrimitive.new(nil, []) }
    assert_raises(InvalidArgumentError) { array.append(nil) }

    output = MockBitOutputStream.new
    array.write_to(output)
    bits = output.bit_string
    assert bits.start_with?(format("%032b", array.length))
    decoded = ArrayPrimitive.read_from(MockBitInputStream.new(bits), u(0))
    assert_equal array, decoded
    assert_equal array.to_a, decoded.to_a

    empty = ArrayPrimitive.new(u(0))
    empty_output = MockBitOutputStream.new
    empty.write_to(empty_output)
    assert_equal empty,
                 ArrayPrimitive.read_from(MockBitInputStream.new(empty_output.bit_string), u(0))

    count_too_large = format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      ArrayPrimitive.read_from(MockBitInputStream.new(count_too_large), u(0))
    end
  end

  def test_array_supports_instance_read_from_prototype
    array = ArrayPrimitive.new(ByteValue.new(0), [ByteValue.new(7), ByteValue.new(8)])
    output = MockBitOutputStream.new
    array.write_to(output)
    decoded = ArrayPrimitive.read_from(MockBitInputStream.new(output.bit_string), ByteValue.new(0))
    assert_equal [ByteValue.new(7), ByteValue.new(8)], decoded.values
  end

  def test_array_alias_and_no_core_shadowing
    refute DCP.const_defined?(:Array, false)
    refute DCP.const_defined?(:Symbol, false)
    assert_same DCP::ArrayPrimitive, DCP::ValuesArray
    assert_operator DCP::ArrayPrimitive, :<, Object
  end

  def test_indexed_array_mapping_and_wire_roundtrip
    indexed = IndexedArray.new(u(0))
    indexed.put(5, u(12))
    indexed.put(2, u(34))
    assert_equal 2, indexed.length
    assert_equal 2, indexed.size
    assert indexed.contains_index?(5)
    assert indexed.include?(5)
    assert_equal u(12), indexed[5]
    assert_nil indexed.get(3)
    assert_equal u(9), indexed.get(3, u(9))
    assert_equal [2, 5], indexed.keys
    assert_equal [2, 5], indexed.entries.keys
    assert_equal [u(34), u(12)], indexed.values
    assert indexed.include?(5)
    refute indexed.include?(3)
    refute indexed.include?("x")

    indexed[7] = u(70)
    assert_equal u(70), indexed.remove(7)
    assert_nil indexed.remove(7)
    indexed[7] = u(71)
    indexed.delete(7)
    assert_raises(KeyError) { indexed[7] }

    assert_raises(InvalidArgumentError) { indexed.put(-1, u(1)) }
    assert_raises(InvalidArgumentError) { indexed.put(1 << 31, u(1)) }
    assert_raises(InvalidArgumentError) { indexed.put(1, nil) }
    assert_raises(InvalidArgumentError) { IndexedArray.new(nil) }

    output = MockBitOutputStream.new
    indexed.write_to(output)
    decoded = IndexedArray.read_from(MockBitInputStream.new(output.bit_string), u(0))
    assert_equal 2, decoded.size
    assert_equal u(12), decoded.get(5)
    assert_equal u(34), decoded.get(2)
    assert_equal [2, 5], decoded.entries.keys

    malformed = format("%032b", 1) + format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      IndexedArray.read_from(MockBitInputStream.new(malformed), u(0))
    end
  end

  def test_sparse_array_set_get_entries_and_wire_roundtrip
    default_value = u(0)
    sparse = SparseArray.new(u(0), 10, default_value)
    sparse.set(3, u(7))
    sparse.set(5, default_value)
    sparse.set(9, u(255))
    assert_equal 10, sparse.length
    assert_equal 10, sparse.size
    refute sparse.empty?
    assert_equal 2, sparse.sparse_size
    assert_equal default_value, sparse.default_value
    assert_equal default_value, sparse.get(0)
    assert_equal u(7), sparse.get(3)
    assert_equal u(7), sparse[3]
    assert_equal [3, 9], sparse.entries.keys
    assert_equal [3, 9], sparse.keys
    assert_equal [u(0), u(0), u(0), u(7), u(0), u(0), u(0), u(0), u(0), u(255)],
                 sparse.to_a
    assert sparse.include?(0)
    refute sparse.include?(10)

    sparse[9] = default_value
    assert_equal 1, sparse.sparse_size
    sparse[9] = u(255)
    assert_raises(IndexOutOfBoundsError) { sparse.get(10) }
    assert_raises(IndexOutOfBoundsError) { sparse.get(-1) }
    assert_raises(IndexOutOfBoundsError) { sparse.set(10, u(1)) }
    assert_raises(InvalidArgumentError) { sparse.set(1, nil) }
    assert_raises(InvalidArgumentError) { SparseArray.new(nil) }
    assert_raises(InvalidArgumentError) { SparseArray.new(u(0), 5, nil) }
    assert_raises(InvalidArgumentError) { SparseArray.new(u(0), -1, u(0)) }
    assert_raises(InvalidArgumentError) { SparseArray.new(u(0), 1 << 31, u(0)) }

    empty = SparseArray.new(u(0))
    assert_equal 0, empty.length
    assert_equal u(0), empty.default_value
    assert_equal 0, empty.sparse_size
    assert empty.empty?

    output = MockBitOutputStream.new
    sparse.write_to(output)
    decoded = SparseArray.read_from(MockBitInputStream.new(output.bit_string), u(0))
    assert_equal 10, decoded.length
    assert_equal default_value, decoded.get(0)
    assert_equal u(7), decoded.get(3)
    assert_equal u(255), decoded.get(9)
    assert_equal 2, decoded.sparse_size

    malformed_length = format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      SparseArray.read_from(MockBitInputStream.new(malformed_length), u(0))
    end
    malformed_index = format("%032b", 10) + format("%08b", 0) +
                      format("%032b", 1) + format("%032b", 10)
    assert_raises(InvalidArgumentError) do
      SparseArray.read_from(MockBitInputStream.new(malformed_index), u(0))
    end
  end

  def test_sparse_array_support_sorts_entries_and_validates
    entries = { 9 => u(90), 2 => u(20) }
    output = MockBitOutputStream.new
    SparseArraySupport.write_entries(output, entries)
    assert output.bit_string.start_with?(format("%032b", 2) + format("%032b", 2))
    decoded = SparseArraySupport.read_entries(MockBitInputStream.new(output.bit_string), u(0), 10)
    assert_equal({ 2 => u(20), 9 => u(90) }, decoded)
    assert_equal [2, 9], decoded.keys
    assert_raises(InvalidArgumentError) do
      SparseArraySupport.write_entries(MockBitOutputStream.new, nil)
    end
    assert_raises(NoMethodError) { SparseArraySupport.new }
  end

  def test_map_ser_de_preserves_order_and_roundtrips
    mapping = MapSerDe.new(u(0), u(0))
    assert_nil mapping.put(u(2), u(20))
    assert_nil mapping.put(u(1), u(10))
    assert_equal u(20), mapping.put(u(2), u(22))
    assert_equal 2, mapping.length
    assert_equal 2, mapping.size
    assert_equal u(10), mapping.get(u(1))
    assert_equal u(22), mapping[u(2)]
    assert_equal [u(2), u(1)], mapping.keys
    assert_equal [2, 1], mapping.keys.map(&:value)
    assert_equal [[u(2), u(22)], [u(1), u(10)]], mapping.entries
    assert mapping.include?(u(1))
    mapping[u(3)] = u(30)
    assert_equal u(30), mapping.delete(u(3))
    assert_raises(KeyError) { mapping[u(3)] }
    assert_nil mapping.delete(u(3))
    assert_raises(InvalidArgumentError) { mapping.put(nil, u(1)) }
    assert_raises(InvalidArgumentError) { mapping.put(u(1), nil) }
    assert_raises(InvalidArgumentError) { MapSerDe.new(nil, u(0)) }
    assert_raises(InvalidArgumentError) { MapSerDe.new(u(0), nil) }

    output = MockBitOutputStream.new
    mapping.write_to(output)
    assert output.bit_string.start_with?(format("%032b", 2))
    decoded = MapSerDe.read_from(MockBitInputStream.new(output.bit_string), u(0), u(0))
    assert_equal [[u(2), u(22)], [u(1), u(10)]], decoded.entries
    assert_equal [u(2), u(1)], decoded.keys

    count_too_large = format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      MapSerDe.read_from(MockBitInputStream.new(count_too_large), u(0), u(0))
    end
  end

  def test_object_ser_de_roundtrips_supported_values_and_tags
    values = [
      nil,
      true,
      false,
      -123_456,
      INT_MIN,
      INT_MAX,
      LONG_MIN,
      LONG_MAX,
      1 << 40,
      Math::PI,
      "hello object",
      "café 😀",
      "".b,
      "\x01\x02\x03\xFF".b
    ]
    values.each do |value|
      output = ByteArrayBitOutputStream.new
      ObjectSerDe.write_to(output, value)
      encoded = output.to_bytes
      decoded = ObjectSerDe.read_from(ByteArrayBitInputStream.new(encoded))
      if value.nil?
        assert_nil decoded
      else
        assert_equal value, decoded, "roundtrip #{value.inspect}"
      end
    end

    tags = [
      [nil, "00000000"],
      [true, "00000001"],
      [false, "00000001"],
      [1, "00000010"],
      [1 << 40, "00000011"],
      [1.5, "00000100"],
      ["a", "00000101"],
      ["a".b, "00000110"]
    ]
    tags.each do |value, expected_tag|
      tag_output = MockBitOutputStream.new
      ObjectSerDe.write_to(tag_output, value)
      assert tag_output.bit_string.start_with?(expected_tag)
    end

    assert_raises(InvalidArgumentError) do
      ObjectSerDe.write_to(MockBitOutputStream.new, Object.new)
    end
    assert_raises(InvalidArgumentError) do
      ObjectSerDe.write_to(MockBitOutputStream.new, 1 << 63)
    end
    assert_raises(InvalidArgumentError) do
      ObjectSerDe.read_from(ByteArrayBitInputStream.new("\x63".b))
    end
    assert_raises(InvalidArgumentError) do
      ObjectSerDe.read_from(ByteArrayBitInputStream.new([5, 10, 0, 0, 0, 1].pack("C*")))
    end
  end

  def test_interleaving_iterator_variants_and_validation
    first = [1, 2, 3]
    second = [4, 5, 6, 7]
    third = [8, 9, 10]

    assert_equal [1, 4, 2, 5, 3, 6, 7],
                 InterleavingIterator.new(1, first, second).to_a
    assert_equal [1, 2, 8, 9, 3, 10],
                 InterleavingIterator.new(2, first, third).to_a
    assert_equal [1, 2, 3],
                 InterleavingIterator.new(2, first, []).to_a
    assert_equal [], InterleavingIterator.new(1).to_a
    nested_sources = [[1, 2], [3]]
    assert_equal [1, 3, 2], InterleavingIterator.new(1, nested_sources).to_a
    assert_equal [1, 4, 2, 5, 3, 6, 7],
                 InterleavingIterator.new(1, first.each, second).to_a

    iterator = InterleavingIterator.new(1, first, second)
    assert_instance_of Enumerator, iterator.each
    assert_raises(InvalidArgumentError) { InterleavingIterator.new(0, first) }
    assert_raises(InvalidArgumentError) { InterleavingIterator.new(1, nil) }
    7.times { iterator.next_item }
    assert_raises(StopIteration) { iterator.next_item }
  end

  def test_slurm_iterator_permutation_and_validation
    size = 10
    values = SlurmIterator.new(size).to_a
    assert_equal size, values.length
    assert_equal (0...size).to_a, values.sort
    assert_equal size, values.uniq.length
    assert_equal [0, 3, 6, 9, 2, 5, 8, 1, 4, 7], SlurmIterator.new(10, 3).to_a
    assert_equal [], SlurmIterator.new(0).to_a
    assert_equal [0], SlurmIterator.new(1).to_a
    assert_equal [], SlurmIterator.new(0, -5).to_a

    iterator = SlurmIterator.new(2, 1)
    assert_instance_of Enumerator, iterator.each
    assert_equal 0, iterator.next_item
    assert_equal 1, iterator.next_item
    assert_raises(StopIteration) { iterator.next_item }
    assert_raises(InvalidArgumentError) { SlurmIterator.new(-1) }
    assert_raises(InvalidArgumentError) { SlurmIterator.new(10, 0) }
    assert_raises(InvalidArgumentError) { SlurmIterator.new(10, 2) }
  end

  def test_zigzag_iterator_sequence_and_validation
    iterator = ZigZagIterator.new(8)
    assert_instance_of Enumerator, iterator.each
    assert_equal [0, -1, 1, -2, 2, -3, 3, -4], iterator.to_a
    assert_equal [], ZigZagIterator.new(0).to_a
    assert_equal [0, -1, 1, -2, 2, -3], ZigZagIterator.new.take(6)
    assert_raises(InvalidArgumentError) { ZigZagIterator.new(-1) }
    [0, 1, -1, 2, -2, LONG_MAX, LONG_MIN, 123_456_789, -123_456_789].each do |value|
      assert_equal value,
                   ZigZagUtil.zigzag_decode(ZigZagUtil.zigzag_encode(value))
    end
  end

  def test_symbol_state_and_symbol_counters
    state = SymbolState.new(4)
    assert_equal 4, state.index_value
    assert_equal 4, state.key
    assert_equal 0, state.number_of_occurrences
    assert_equal 1, state.increment_and_get
    assert_equal 2, state.increment_and_get
    assert_equal 2, state.occurrences
    assert_equal 2, state.number_of_occurences

    symbol = SampleSymbol.new(7)
    assert_equal 7, symbol.index_value
    assert_equal 7, symbol.key
    assert_equal 0, symbol.number_of_occurrences
    assert_equal 1, symbol.increment_and_get
    assert_equal 2, symbol.increment_and_get
    assert_equal 2, symbol.number_of_occurences
    assert_same symbol.symbol_state, symbol.state
    assert_equal 7, symbol.state.index_value
    assert_raises(InvalidArgumentError) { SampleSymbol.new(nil) }
  end

  def test_trie_insert_lookup_codes_and_prefix
    trie = Trie.new
    trie.insert("ab", 2, 7)
    trie.insert("abcd", 4, 9)
    trie.insert([98, 97], 2, 11)
    trie.insert("ab", 2, 7)
    assert_equal 3, trie.length
    assert_equal 3, trie.size
    assert trie.contains("ab")
    assert trie.include?("ab")
    assert trie.contains([98, 97])
    refute trie.contains("abc")
    assert trie.starts_with("ab")
    refute trie.starts_with("zz")
    assert trie.starts_with([])
    assert_equal 7, trie.code_for("ab", 2)
    assert_equal 7, trie.code_for("abc", 2)
    assert_equal(-1, trie.code_for("abc"))
    assert_equal(-1, trie.code_for("zz", 2))
    assert_equal 4, trie.longest_prefix_length("abcde", 0)
    assert_equal 2, trie.longest_prefix_length("zab", 1)
    assert_equal 4, trie.longest_prefix_length("abcde")
    assert_raises(InvalidArgumentError) { trie.insert("ab", 3) }
    assert_raises(InvalidArgumentError) { trie.insert("ab", -1) }
    assert_raises(InvalidArgumentError) { trie.longest_prefix_length("abc", 4) }
    assert_raises(InvalidArgumentError) { trie.longest_prefix_length("abc", -1) }
    trie.clear
    assert_equal 0, trie.length
    refute trie.contains("ab")
    refute trie.starts_with("a")

    text_trie = Trie.new
    text_trie.insert("hello")
    assert text_trie.include?("hello")
    assert_equal(-1, text_trie.code_for("hello"))
  end

  def test_string_trie_operations_serialization_and_validation
    trie = StringTrie.new
    trie.insert("car")
    trie.insert("cat")
    trie.insert("cart")
    trie.insert("dog")
    assert_equal 4, trie.length
    assert_equal 4, trie.size
    assert trie.contains("car")
    assert trie.contains("cart")
    assert trie.include?("car")
    refute trie.include?("ca")
    refute trie.contains("ca")
    assert trie.starts_with("ca")
    assert trie.starts_with("do")
    refute trie.starts_with("dx")
    assert_equal %w[car cat cart dog], trie.words
    assert_equal %w[car cat cart dog], trie.to_a
    trie.insert("car")
    assert_equal 4, trie.size
    assert_raises(InvalidArgumentError) { trie.insert(nil) }

    output = MockBitOutputStream.new
    trie.write_to(output)
    decoded = StringTrie.read_from(MockBitInputStream.new(output.bit_string))
    assert_equal 4, decoded.size
    assert decoded.contains("car")
    assert decoded.contains("cat")
    assert decoded.contains("cart")
    assert decoded.contains("dog")
    refute decoded.contains("ca")
    assert_equal %w[car cat cart dog], decoded.words

    unicode_trie = StringTrie.new
    unicode_trie.insert("café")
    unicode_trie.insert("😀")
    unicode_output = ByteArrayBitOutputStream.new
    unicode_trie.write_to(unicode_output)
    unicode_decoded = StringTrie.read_from(
      ByteArrayBitInputStream.new(unicode_output.to_bytes)
    )
    assert_equal ["café", "😀"], unicode_decoded.words

    trie.clear
    assert_equal 0, trie.size
    assert_equal [], trie.words
    malformed = format("%032b", 1) + format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      StringTrie.read_from(MockBitInputStream.new(malformed))
    end
  end

  def test_symbol_table_codes_occurrences_and_roundtrip
    table = SymbolTable.new
    assert_equal 0, table.add("alpha")
    assert_equal 1, table.add("beta")
    assert_equal 0, table.add("alpha")
    assert_equal 2, table.length
    assert_equal 2, table.size
    assert_equal 2, table.get_occurrences(0)
    assert_equal 1, table.get_occurrences(1)
    assert_equal "beta", table.get_symbol(1)
    assert_equal "alpha", table[0]
    assert_equal 0, table.get_code("alpha")
    assert_nil table.get_code("missing")
    assert_equal %w[alpha beta], table.symbols
    assert_equal %w[alpha beta], table.to_a
    assert table.include?("alpha")
    refute table.include?("missing")
    assert_raises(IndexOutOfBoundsError) { table.get_symbol(-1) }
    assert_raises(IndexOutOfBoundsError) { table.get_symbol(2) }
    assert_raises(IndexOutOfBoundsError) { table.get_occurrences(2) }
    assert_raises(InvalidArgumentError) { table.add(nil) }

    output = MockBitOutputStream.new
    table.write_to(output)
    decoded = SymbolTable.read_from(MockBitInputStream.new(output.bit_string))
    assert_equal 2, decoded.size
    assert_equal 0, decoded.get_code("alpha")
    assert_equal 1, decoded.get_code("beta")
    assert_equal 2, decoded.get_occurrences(0)
    assert_equal 1, decoded.get_occurrences(1)
    assert_equal %w[alpha beta], decoded.symbols

    empty = SymbolTable.new
    empty_output = MockBitOutputStream.new
    empty.write_to(empty_output)
    assert_equal 0, SymbolTable.read_from(MockBitInputStream.new(empty_output.bit_string)).size

    unicode_table = SymbolTable.new
    unicode_table.add("café")
    unicode_table.add("😀")
    unicode_output = ByteArrayBitOutputStream.new
    unicode_table.write_to(unicode_output)
    unicode_decoded = SymbolTable.read_from(
      ByteArrayBitInputStream.new(unicode_output.to_bytes)
    )
    assert_equal ["café", "😀"], unicode_decoded.symbols

    malformed = format("%032b", 1 << 31)
    assert_raises(InvalidArgumentError) do
      SymbolTable.read_from(MockBitInputStream.new(malformed))
    end
  end

  def test_symbol_multiton_bijection_and_iterator
    multiton = SymbolMultiton.new(->(key) { SampleSymbol.new(key) })
    first = multiton.intern(3)
    assert_equal 3, first.index_value
    assert_equal 1, multiton.size
    assert_equal 1, multiton.length
    assert multiton.contains_key(3)
    assert multiton.include?(3)
    refute multiton.contains_key(4)
    assert_same first, multiton.get(3)
    assert_nil multiton.get(4)
    assert_equal 3, multiton.key_of(first)
    assert multiton.contains(first)
    refute multiton.contains(SampleSymbol.new(3))
    assert_same first, multiton.intern(3)
    assert_equal [first], multiton.symbols
    assert_equal [first], multiton.to_a

    assert_raises(InvalidArgumentError) { multiton.key_of(SampleSymbol.new(3)) }
    assert_raises(InvalidArgumentError) { multiton.intern(nil) }
    assert_raises(InvalidArgumentError) { SymbolMultiton.new(nil) }

    lazy = multiton.iterator([1, 3, 2])
    assert_instance_of SymbolIterator, lazy
    assert_equal 1, multiton.size
    assert_equal 1, lazy.next.index_value
    assert_equal 2, multiton.size
    assert_equal 3, lazy.next.index_value
    assert_equal 2, lazy.next.index_value
    assert_equal 3, multiton.size
    assert_raises(StopIteration) { lazy.next }
    assert_equal 1, multiton.intern(1).index_value

    block_multiton = SymbolMultiton.new { |key| SampleSymbol.new(key) }
    assert_equal 5, block_multiton.intern(5).index_value
  end

  def test_symbol_multiton_creator_failures
    shared = SampleSymbol.new(1)
    multiton = SymbolMultiton.new(->(_key) { shared })
    assert_same shared, multiton.intern(1)
    assert_raises(InvalidArgumentError) { multiton.intern(2) }

    none_multiton = SymbolMultiton.new(->(_key) { nil })
    assert_raises(InvalidArgumentError) { none_multiton.intern(1) }
  end

  def test_symbol_sequence_codec_roundtrip
    factory = ->(key) { SampleSymbol.new(key) }
    codec = SymbolSequenceCodec.new(factory)
    symbols = [2, 1, 2, 2, 1].map { |key| SampleSymbol.new(key) }
    output = ByteArrayBitOutputStream.new
    codec.write_to(output, symbols)
    decoded = codec.read_from(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal [2, 1, 2, 2, 1], decoded.map(&:index_value)

    empty_output = ByteArrayBitOutputStream.new
    codec.write_to(empty_output, [])
    assert_equal [], codec.read_from(ByteArrayBitInputStream.new(empty_output.to_bytes))

    keyed_codec = SymbolSequenceCodec.new(factory, ->(symbol) { symbol.index_value })
    keyed_output = ByteArrayBitOutputStream.new
    keyed_codec.write_to(keyed_output, symbols)
    keyed_decoded = keyed_codec.read_from(
      ByteArrayBitInputStream.new(keyed_output.to_bytes)
    )
    assert_equal [2, 1, 2, 2, 1], keyed_decoded.map(&:index_value)

    single_output = ByteArrayBitOutputStream.new
    single_codec = SymbolSequenceCodec.new(factory)
    single_codec.write_to(single_output, [SampleSymbol.new(5)])
    assert_equal [5],
                 single_codec.read_from(ByteArrayBitInputStream.new(single_output.to_bytes))
                              .map(&:index_value)
  end

  def test_symbol_sequence_codec_validation_and_fallback_table
    codec = SymbolSequenceCodec.new(->(key) { SampleSymbol.new(key) })
    output = ByteArrayBitOutputStream.new
    assert_raises(InvalidArgumentError) { codec.write_to(output, nil) }
    assert_raises(InvalidArgumentError) { codec.write_to(output, [nil]) }
    assert_raises(InvalidArgumentError) { SymbolSequenceCodec.new(nil) }

    encoded = ByteArrayBitOutputStream.new
    codec.write_to(encoded, [SampleSymbol.new(1), SampleSymbol.new(2)])
    bytes = encoded.to_bytes
    bad_factory = SymbolSequenceCodec.new(->(_key) { nil })
    assert_raises(InvalidArgumentError) do
      bad_factory.read_from(ByteArrayBitInputStream.new(bytes))
    end

    table = SymbolSequenceCodec::FallbackHuffman.build([2, 1], [2, 3], 62)
    assert_equal 2, table.symbol_count
    write_output = MockBitOutputStream.new
    table.write_symbol(write_output, 1)
    table.write_symbol(write_output, 2)
    assert_equal "01", write_output.bit_string
    read_input = MockBitInputStream.new("01")
    assert_equal 1, table.read_symbol(read_input)
    assert_equal 2, table.read_symbol(read_input)
  end

  def test_rank_select_bit_vector_rank_select_and_boundaries
    bits = [true, false, true, true, false, false, true, false, true]
    vector = RankSelectBitVector.new(bits)
    assert_equal 9, vector.length
    assert_equal 9, vector.size
    assert_equal 5, vector.cardinality
    assert_equal bits, vector.to_a
    assert_equal true, vector[0]
    assert_equal false, vector.get(1)
    assert_equal [false, true, true], vector[1..3]
    assert_equal 3, vector.rank(true, 4)
    assert_equal 1, vector.rank(false, 4)
    assert_equal 2, vector.select(true, 2)
    assert_equal 4, vector.select(false, 2)
    assert_equal 2, vector.select1(2)
    assert_equal 4, vector.select0(2)

    ones = 0
    (0..bits.length).each do |position|
      assert_equal ones, vector.rank1(position)
      assert_equal position - ones, vector.rank0(position)
      ones += 1 if position < bits.length && bits[position]
    end
    occurrence1 = 0
    occurrence0 = 0
    bits.each_with_index do |bit, index|
      if bit
        occurrence1 += 1
        assert_equal index, vector.select1(occurrence1)
      else
        occurrence0 += 1
        assert_equal index, vector.select0(occurrence0)
      end
    end

    assert_raises(InvalidArgumentError) { vector.select1(0) }
    assert_raises(InvalidArgumentError) { vector.select1(6) }
    assert_raises(InvalidArgumentError) { vector.select0(5) }
    assert_raises(IndexOutOfBoundsError) { vector.rank1(bits.length + 1) }
    assert_raises(IndexOutOfBoundsError) { vector.rank0(-1) }
    assert_raises(IndexOutOfBoundsError) { vector.get(bits.length) }
    assert_raises(IndexOutOfBoundsError) { vector[-1] }
    assert_raises(InvalidArgumentError) { RankSelectBitVector.new(nil) }
    assert_equal RankSelectBitVector.new(bits), vector
    refute vector == Object.new
  end

  def test_rank_select_empty_full_and_word_boundaries
    empty = RankSelectBitVector.new([])
    assert_equal 0, empty.length
    assert empty.empty?
    assert_equal 0, empty.cardinality
    assert_equal 0, empty.rank1(0)
    assert_equal 0, empty.rank0(0)
    assert_equal [], empty.to_a
    assert_raises(InvalidArgumentError) { empty.select1(1) }

    all_true = [true] * 130
    full = RankSelectBitVector.new(all_true)
    assert_equal 130, full.cardinality
    assert_equal 64, full.rank1(64)
    assert_equal 130, full.rank1(130)
    assert_equal 129, full.select1(130)
    assert_equal 64, full.select1(65)
    assert_raises(InvalidArgumentError) { full.select0(1) }

    mixed = RankSelectBitVector.new(([true] * 64) + ([false] * 64))
    assert_equal 64, mixed.rank1(64)
    assert_equal 0, mixed.rank0(64)
    assert_equal 64, mixed.rank0(128)
    assert_equal 64, mixed.select0(1)
    assert_equal 127, mixed.select0(64)
    assert_equal 63, mixed.select1(64)
  end

  def test_wavelet_tree_access_rank_and_range_count
    values = [1, 0, 2, 1, 3, 1, 0, 2, 4, 1, 4, 0]
    tree = WaveletTree.new(values)
    assert_equal values.length, tree.length
    assert_equal values.length, tree.size
    assert_equal 4, tree.max_value
    values.each_with_index do |value, index|
      assert_equal value, tree.access(index)
      assert_equal value, tree[index]
    end
    (0...5).each do |value|
      (0..values.length).each do |position|
        expected = values[0...position].count(value)
        assert_equal expected, tree.rank(value, position)
      end
    end
    assert_equal 0, tree.rank(99, values.length)
    assert_equal 4, tree.range_count(1, 0, values.length)
    assert_equal 2, tree.range_count(1, 2, 8)
    assert_equal 4, tree.range_count(1, 2, 2, 8)
    assert_equal values.length, tree.range_count(0, 4, 0, values.length)

    assert_raises(IndexOutOfBoundsError) { tree.access(values.length) }
    assert_raises(IndexOutOfBoundsError) { tree.access(-1) }
    assert_raises(IndexOutOfBoundsError) { tree.rank(0, values.length + 1) }
    assert_raises(IndexOutOfBoundsError) { tree.rank(0, -1) }
    assert_raises(InvalidArgumentError) { tree.range_count(3, 2, 0, values.length) }
    assert_raises(IndexOutOfBoundsError) { tree.range_count(0, 5, -1, 2) }
    assert_raises(IndexOutOfBoundsError) do
      tree.range_count(0, 5, 2, values.length + 1)
    end
    assert_raises(IndexOutOfBoundsError) { tree.range_count(0, 5, 4, 2) }
    assert_raises(InvalidArgumentError) { WaveletTree.new([-1]) }
    assert_raises(InvalidArgumentError) { WaveletTree.new(nil) }
  end

  def test_wavelet_tree_quantiles_empty_and_validation
    tree = WaveletTree.new([3, 1, 4, 1, 5, 9, 2, 6])
    assert_equal 3, tree.range_count(1, 2, 0, 8)
    assert_equal 5, tree.range_count(1, 4, 0, 8)
    assert_equal 3, tree.range_count(2, 5, 2, 7)
    assert_equal 1, tree.quantile(0, 8, 0)
    assert_equal 2, tree.quantile(0, 8, 2)
    assert_equal 9, tree.quantile(0, 8, 7)
    assert_equal 5, tree.quantile(2, 5, 2)
    assert_raises(InvalidArgumentError) { tree.quantile(0, 8, -1) }
    assert_raises(InvalidArgumentError) { tree.quantile(0, 8, 8) }
    assert_raises(IndexOutOfBoundsError) { tree.quantile(4, 2, 0) }
    assert_raises(IndexOutOfBoundsError) { tree.quantile(0, 9, 0) }

    empty = WaveletTree.new([])
    assert_equal 0, empty.length
    assert empty.empty?
    assert_equal 0, empty.max_value
    assert_equal 0, empty.rank(0, 0)
    assert_equal 0, empty.range_count(0, 5, 0, 0)
    assert_raises(InvalidArgumentError) { empty.quantile(0, 0, 0) }
    assert_raises(IndexOutOfBoundsError) { empty.access(0) }
  end

  def test_compressed_query_support_wavelet_queries
    tree = WaveletTree.new([3, 1, 4, 1, 5, 9, 2, 6])
    assert_equal 3, CompressedQuerySupport.range_count(tree, 1, 2, 0, 8)
    assert_equal 5, CompressedQuerySupport.range_count(tree, 1, 4, 0, 8)
    assert_equal 3, CompressedQuerySupport.range_count(tree, 2, 5, 2, 7)
    assert_equal 1, CompressedQuerySupport.quantile(tree, 0, 8, 0)
    assert_equal 2, CompressedQuerySupport.quantile(tree, 0, 8, 2)
    assert_equal 9, CompressedQuerySupport.quantile(tree, 0, 8, 7)
    assert_equal 5, CompressedQuerySupport.quantile(tree, 2, 5, 2)
    assert_equal 2, CompressedQuerySupport.equality_count(tree, 1, 0, 8)
    assert_equal [1, 3], CompressedQuerySupport.equality_filter(tree, 1)
    assert_equal [], CompressedQuerySupport.equality_filter(tree, 99)
    assert_equal 0, CompressedQuerySupport.range_count(tree, 20, 30, 0, 8)
    assert_equal 0, CompressedQuerySupport.range_count(tree, 0, 0, 0, 0)

    empty = WaveletTree.new([])
    assert_equal 0, CompressedQuerySupport.range_count(empty, 0, 5, 0, 0)
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.quantile(empty, 0, 0, 0)
    end
    assert_raises(IndexOutOfBoundsError) do
      CompressedQuerySupport.equality_count(tree, 1, -1, 2)
    end
    assert_raises(IndexOutOfBoundsError) do
      CompressedQuerySupport.equality_count(tree, 1, 4, 2)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.range_count(nil, 0, 1, 0, 0)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.quantile(nil, 0, 0, 0)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.equality_count(nil, 0, 0, 0)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.equality_filter(nil, 0)
    end
  end

  def test_compressed_query_support_rank_select_queries
    vector = RankSelectBitVector.new([true, false, true, true, false, true])
    assert_equal 2, CompressedQuerySupport.range_count_ones(vector, 0, 3)
    assert_equal 1, CompressedQuerySupport.range_count_zeros(vector, 0, 3)
    assert_equal 3, CompressedQuerySupport.range_count_ones(vector, 2, 6)
    assert_equal 1, CompressedQuerySupport.range_count_zeros(vector, 2, 6)
    assert_equal [0, 2, 3, 5], CompressedQuerySupport.equality_filter(vector, true)
    assert_equal [1, 4], CompressedQuerySupport.equality_filter(vector, false)

    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.range_count_ones(nil, 0, 0)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.range_count_zeros(nil, 0, 0)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.equality_filter(nil, true)
    end
    assert_raises(IndexOutOfBoundsError) do
      CompressedQuerySupport.range_count_ones(vector, -1, 2)
    end
    assert_raises(IndexOutOfBoundsError) do
      CompressedQuerySupport.range_count_ones(vector, 2, 9)
    end
    assert_raises(IndexOutOfBoundsError) do
      CompressedQuerySupport.range_count_zeros(vector, 4, 2)
    end
  end

  def test_compressed_query_support_bitmap_queries_with_stub
    bitmap = StubBitmap.new([5, 1, 9, 3, 7, 100_000])
    assert_equal 3, CompressedQuerySupport.range_count(bitmap, 1, 5)
    assert_equal 0, CompressedQuerySupport.range_count(bitmap, 6, 6)
    assert_equal 1, CompressedQuerySupport.quantile(bitmap, 0)
    assert_equal 5, CompressedQuerySupport.quantile(bitmap, 2)
    assert_equal 100_000, CompressedQuerySupport.quantile(bitmap, 5)
    assert CompressedQuerySupport.contains(bitmap, 9)
    refute CompressedQuerySupport.contains(bitmap, 10)

    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.range_count(nil, 0, 1)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.range_count(bitmap, 5, 1)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.quantile(nil, 0)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.quantile(bitmap, -1)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.quantile(bitmap, 6)
    end
    assert_raises(InvalidArgumentError) do
      CompressedQuerySupport.contains(nil, 0)
    end
  end

  def test_compressed_query_support_roaring_when_available
    unless DCP.const_defined?(:RoaringBitmap, false)
      roaring_path = File.expand_path(
        "../lib/dcp/entities/codes/dictionary/roaring_bitmap", __dir__
      )
      require roaring_path if File.exist?("#{roaring_path}.rb")
    end
    skip "DCP::RoaringBitmap is not available yet" unless DCP.const_defined?(:RoaringBitmap, false)

    bitmap = DCP::RoaringBitmap.new
    [5, 1, 9, 3, 7, 100_000].each { |value| bitmap.add(value) }
    assert_equal 3, CompressedQuerySupport.range_count(bitmap, 1, 5)
    assert_equal 0, CompressedQuerySupport.range_count(bitmap, 6, 6)
    assert_equal 1, CompressedQuerySupport.quantile(bitmap, 0)
    assert_equal 5, CompressedQuerySupport.quantile(bitmap, 2)
    assert_equal 100_000, CompressedQuerySupport.quantile(bitmap, 5)
    assert CompressedQuerySupport.contains(bitmap, 9)
    refute CompressedQuerySupport.contains(bitmap, 10)
  end
end
