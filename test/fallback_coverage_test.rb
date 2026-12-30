# frozen_string_literal: true

require_relative "test_helper"

class FallbackCoverageTest < Minitest::Test
  include DCP

  class FallbackCoverageCopyCodec
    include DCP::ByteCodec

    def encode_to(output, input, hint)
      hint.times { output.write_byte(input.read_byte) }
      nil
    end

    def decode_from(input, output, hint)
      hint.times { output.write_byte(input.read_byte) }
      nil
    end
  end

  class FallbackCoverageBufferingCodec
    include DCP::BufferingBitStreamCodec
  end

  def setup
    @original_progressive_hint = DCP::ProgressiveHint if DCP.const_defined?(:ProgressiveHint, false)
  end

  def test_byte_codec_encode_decode_and_buffering
    exercise_byte_codec_encode_decode_and_buffering
  end

  def test_statistical_min_heap_operations
    exercise_statistical_min_heap
  end

  def test_progressive_hint_fallback_used_when_constant_missing
    original = DCP::ProgressiveHint
    fallback_path = File.expand_path("../lib/dcp/entities/audio/progressive_hint_fallback.rb", __dir__)

    with_removed_constants([:ProgressiveHint], fallback_path) do
      klass = DCP::ProgressiveHint
      refute_same original, klass

      unbounded = klass.new(10)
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

      bounded = klass.new(20, 100, 2)
      assert_equal [20, 100, 2], [bounded.logical_unit_count, bounded.max_bits_to_read, bounded.max_quality_layer]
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

      options_hint = klass.new(5, nil, nil, max_bits_to_read: 50, max_quality_layer: 1)
      assert_equal [5, 50, 1],
                   [options_hint.logical_unit_count, options_hint.max_bits_to_read,
                    options_hint.max_quality_layer]
      override_hint = klass.new(5, 10, 4, max_bits_to_read: 20)
      assert_equal 20, override_hint.max_bits_to_read
      assert_equal 4, override_hint.max_quality_layer
      option_limits = klass.with_limits(7, max_bits_to_read: 60, max_quality_layer: 2)
      assert_equal [7, 60, 2],
                   [option_limits.logical_unit_count, option_limits.max_bits_to_read,
                    option_limits.max_quality_layer]
      positional = klass.with_limits(7, 70, 3)
      assert_equal [7, 70, 3], [positional.logical_unit_count, positional.max_bits_to_read,
                                positional.max_quality_layer]

      error = assert_raises(DCP::InvalidArgumentError) { klass.new(1, unknown: true) }
      assert_equal "Unknown ProgressiveHint options: unknown", error.message
      error = assert_raises(DCP::InvalidArgumentError) { klass.new(-1) }
      assert_match(/Logical unit count must be non-negative/, error.message)
      error = assert_raises(DCP::InvalidArgumentError) { klass.new(1, -1) }
      assert_match(/Max bits to read must be non-negative/, error.message)
      error = assert_raises(DCP::InvalidArgumentError) { klass.new(1, nil, -1) }
      assert_match(/Max quality layer must be non-negative/, error.message)
      error = assert_raises(DCP::InvalidArgumentError) { unbounded.allows_quality_layer(-1) }
      assert_match(/Quality layer must be non-negative/, error.message)
      error = assert_raises(DCP::InvalidArgumentError) { bounded.bit_limit_reached?(-1) }
      assert_match(/Bits read must be non-negative/, error.message)
      error = assert_raises(DCP::InvalidArgumentError) { bounded.remaining_bits(-1) }
      assert_match(/Bits read must be non-negative/, error.message)

      first = klass.new(5, 10, 2)
      same = klass.new(5, 10, 2)
      different_qualities = klass.new(5, 10, 3)
      different_bits = klass.new(5, 11, 2)
      different_units = klass.new(6, 10, 2)
      assert_equal first, same
      assert first == same
      assert first.eql?(same)
      refute first == different_qualities
      refute first == different_bits
      refute first == different_units
      refute first == Object.new
      refute first == nil
      assert_equal first.hash, same.hash
      lookup = { first => :found }
      assert_equal :found, lookup[same]
    end

    assert_same original, DCP::ProgressiveHint
  end

  def test_entropy_fallback_classes
    original_adaptive = DCP::AdaptiveFrequencyModel
    original_ans = DCP::AnsFrequencyTable
    original_arithmetic = DCP::ArithmeticCodingEngine
    base_path = File.expand_path("../lib/dcp/entities/codes/statistical/base.rb", __dir__)

    with_removed_constants(
      %i[AdaptiveFrequencyModel AnsFrequencyTable ArithmeticCodingEngine], base_path
    ) do
      refute_same original_adaptive, DCP::AdaptiveFrequencyModel
      refute_same original_ans, DCP::AnsFrequencyTable
      refute_same original_arithmetic, DCP::ArithmeticCodingEngine

      model = DCP::AdaptiveFrequencyModel.new
      assert_equal 256, model.total
      assert_equal 1, model.frequency(0)
      assert_equal 0, model.cumulative(0)
      assert_equal 1, model.cumulative(1)
      assert_equal 256, model.cumulative(256)
      assert_raises(DCP::IndexOutOfBoundsError) { model.cumulative(-1) }
      assert_raises(DCP::IndexOutOfBoundsError) { model.cumulative(257) }
      assert_raises(DCP::IndexOutOfBoundsError) { model.frequency(-1) }
      assert_raises(DCP::IndexOutOfBoundsError) { model.frequency(256) }
      assert_raises(DCP::IndexOutOfBoundsError) { model.update(-1) }
      assert_raises(DCP::IndexOutOfBoundsError) { model.update(256) }
      assert_equal 0, model.symbol_for_value(0)
      assert_equal 255, model.symbol_for_value(255)
      assert_raises(DCP::InvalidArgumentError) { model.symbol_for_value(256) }
      model.update(0)
      assert_equal 2, model.frequency(0)
      assert_equal 257, model.total
      (1 << 15).times { model.update(0) }
      assert_operator model.total, :<, DCP::AdaptiveFrequencyModel::RESCALE_THRESHOLD
      assert_operator model.frequency(0), :>, 1

      table = DCP::AnsFrequencyTable
      empty_counts = Array.new(256, 0)
      assert_raises(DCP::IndexOutOfBoundsError) { table.normalize(empty_counts.first(10), 1) }
      assert_raises(DCP::InvalidArgumentError) { table.normalize(empty_counts, 0) }
      assert_raises(DCP::InvalidArgumentError) { table.normalize(empty_counts, 1) }

      single = empty_counts.dup
      single[5] = 3
      single_freq = table.normalize(single, 3)
      assert_equal 4096, single_freq[5]
      assert_equal 0, single_freq[0]

      low = empty_counts.dup
      low[1] = 1
      low[2] = 2
      low_freq = table.normalize(low, 1000)
      assert_equal 4096, low_freq.sum
      assert_operator low_freq[2], :>, low_freq[1]

      high = empty_counts.dup
      high[1] = 1
      high[2] = 1000
      high_freq = table.normalize(high, 1000)
      assert_equal 4096, high_freq.sum

      high_with_unit = empty_counts.dup
      high_with_unit[1] = 1
      high_with_unit[2] = 10_000
      high_unit_freq = table.normalize(high_with_unit, 5000)
      assert_equal 4096, high_unit_freq.sum
      assert_operator high_unit_freq[2], :>, high_unit_freq[1]

      exact = empty_counts.dup
      exact[1] = 1000
      exact[2] = 1000
      exact_freq = table.normalize(exact, 2000)
      assert_equal 2048, exact_freq[1]
      assert_equal 2048, exact_freq[2]

      mixed = empty_counts.dup
      mixed[1] = 1000
      mixed[2] = 100
      mixed_freq = table.normalize(mixed, 1000)
      assert_equal 4096, mixed_freq.sum
      assert_operator mixed_freq[1], :>, mixed_freq[2]

      tie = empty_counts.dup
      tie[3] = 5
      tie[4] = 5
      tie_freq = table.normalize(tie, 1000)
      assert_equal 4096, tie_freq.sum

      assert_raises(DCP::IndexOutOfBoundsError) { table.cumulative([0] * 10) }
      cumulative = table.cumulative(single_freq)
      assert_equal 256, cumulative.length
      assert_equal 0, cumulative[0]
      assert_equal 4096, cumulative[6]

      encoder_class = DCP::ArithmeticCodingEngine::Encoder
      decoder_class = DCP::ArithmeticCodingEngine::Decoder
      assert_raises(DCP::InvalidArgumentError) do
        encoder_class.new(DCP::MockBitOutputStream.new).encode(0, 1, 0)
      end
      assert_raises(DCP::InvalidArgumentError) do
        encoder_class.new(DCP::MockBitOutputStream.new).encode(0, 1, -1)
      end

      finish_low_output = DCP::MockBitOutputStream.new
      finish_low = encoder_class.new(finish_low_output)
      assert_nil finish_low.finish
      assert_equal "01", finish_low_output.bit_string

      high_branch_output = DCP::MockBitOutputStream.new
      high_branch = encoder_class.new(high_branch_output)
      assert_nil high_branch.encode(1, 2, 2)
      assert_equal "1", high_branch_output.bit_string

      low_branch_output = DCP::MockBitOutputStream.new
      low_branch = encoder_class.new(low_branch_output)
      assert_nil low_branch.encode(0, 1, 2)
      assert_equal "0", low_branch_output.bit_string

      middle_output = DCP::MockBitOutputStream.new
      middle = encoder_class.new(middle_output)
      assert_nil middle.encode(2, 5, 8)
      assert_equal "", middle_output.bit_string
      assert_nil middle.finish
      assert_equal "011", middle_output.bit_string

      finish_high_output = DCP::MockBitOutputStream.new
      finish_high = encoder_class.new(finish_high_output)
      assert_nil finish_high.encode(2, 8, 8)
      assert_nil finish_high.finish
      assert_equal "10", finish_high_output.bit_string

      sequence_output = DCP::MockBitOutputStream.new
      sequence = encoder_class.new(sequence_output)
      assert_nil sequence.encode(2, 5, 8)
      assert_nil sequence.encode(6, 8, 8)
      assert_equal "100", sequence_output.bit_string
      assert_nil sequence.finish
      assert_equal "10010", sequence_output.bit_string

      zero_decoder = decoder_class.new(DCP::MockBitInputStream.new("0" * 80))
      assert_equal 0, zero_decoder.value(8)
      assert_raises(DCP::InvalidArgumentError) { zero_decoder.value(0) }
      assert_raises(DCP::InvalidArgumentError) { zero_decoder.value(-5) }
      assert_raises(DCP::InvalidArgumentError) { zero_decoder.update(0, 1, 0) }

      assert_nil zero_decoder.update(0, 4, 8)

      high_decoder = decoder_class.new(DCP::MockBitInputStream.new("1" * 80))
      assert_nil high_decoder.update(4, 8, 8)

      middle_decoder = decoder_class.new(DCP::MockBitInputStream.new("1" * 80))
      assert_nil middle_decoder.update(2, 5, 8)

      break_decoder = decoder_class.new(DCP::MockBitInputStream.new("0" * 80))
      assert_nil break_decoder.update(2, 8, 8)

      exercise_byte_codec_encode_decode_and_buffering
      exercise_statistical_min_heap
    end

    assert_same original_adaptive, DCP::AdaptiveFrequencyModel
    assert_same original_ans, DCP::AnsFrequencyTable
    assert_same original_arithmetic, DCP::ArithmeticCodingEngine
  end

  private

  def exercise_byte_codec_encode_decode_and_buffering
    codec = FallbackCoverageCopyCodec.new
    refute codec.buffering?
    assert FallbackCoverageBufferingCodec.new.buffering?

    assert_equal "abc".b, codec.encode("abc")
    assert_equal "ab".b, codec.encode("abc", 2)
    assert_equal "abc".b, codec.decode("abc", 3)
    assert_equal "ab".b, codec.decode("abcd", 2)

    error = assert_raises(DCP::InvalidArgumentError) { codec.encode(nil) }
    assert_equal "Data must not be null.", error.message
    error = assert_raises(DCP::InvalidArgumentError) { codec.encode(123) }
    assert_equal "Data must be a String.", error.message
    error = assert_raises(DCP::InvalidArgumentError) { codec.decode(nil) }
    assert_equal "Encoded data must not be null.", error.message
    error = assert_raises(DCP::InvalidArgumentError) { codec.decode(123) }
    assert_equal "Encoded data must be a String.", error.message
  end

  def exercise_statistical_min_heap
    heap = DCP::StatisticalMinHeap.new { |left, right| left - right }
    assert heap.empty?
    assert_nil heap.peek
    assert_nil heap.pop

    [5, 3, 8, 1, 9, 2].each do |value|
      assert_same heap, heap.push(value)
    end
    refute heap.empty?
    assert_equal 6, heap.size
    assert_equal 6, heap.length
    assert_equal 1, heap.peek
    assert_equal [1, 2, 3, 5, 8, 9], Array.new(6) { heap.pop }
    assert heap.empty?

    right_child_smaller = DCP::StatisticalMinHeap.new { |left, right| left - right }
    [0, 20, 10, 30].each { |value| right_child_smaller.push(value) }
    assert_equal [0, 10, 20, 30], Array.new(4) { right_child_smaller.pop }

    early_stop = DCP::StatisticalMinHeap.new { |left, right| left - right }
    [1, 5, 10, 5].each { |value| early_stop.push(value) }
    assert_equal [1, 5, 5, 10], Array.new(4) { early_stop.pop }

    left_child_only = DCP::StatisticalMinHeap.new { |left, right| left - right }
    [0, 10, 20, 30].each { |value| left_child_only.push(value) }
    assert_equal [0, 10, 20, 30], Array.new(4) { left_child_only.pop }
  end

  def with_removed_constants(names, file)
    originals = {}
    names.each do |name|
      next unless DCP.const_defined?(name, false)

      originals[name] = DCP.const_get(name, false)
      DCP.send(:remove_const, name)
    end
    load file
    yield
  ensure
    names.each do |name|
      DCP.send(:remove_const, name) if DCP.const_defined?(name, false)
      DCP.const_set(name, originals[name]) if originals.key?(name)
    end
  end
end
