# frozen_string_literal: true

require_relative "test_helper"
require "stringio"

class CoreIoTest < Minitest::Test
  include DCP

  def test_bit_helpers
    assert Bit.from_bool(true).true?
    assert Bit.from_bool(false).false?
    assert_equal Bit::TRUE, Bit.from_str("1")
    assert_equal Bit::FALSE, Bit.from_char("0")
    assert_equal Bit::TRUE, Bit.from_int(1)
    assert_equal 1, Bit::TRUE.to_i
    assert_equal "1", Bit::TRUE.to_s
    assert_equal Bit::TRUE, Bit.from_bool(Bit::TRUE)
    assert_raises(InvalidArgumentError) { Bit.from_str("2") }
    assert_raises(InvalidArgumentError) { Bit.from_int(2) }
  end

  def test_bit_buffer
    buffer = BitBuffer.from_string("10110")
    assert_equal 5, buffer.size
    assert_equal "10110", buffer.to_s
    assert_equal [Bit::TRUE, Bit::FALSE, Bit::TRUE, Bit::TRUE, Bit::FALSE], buffer.to_a
    assert_equal Bit::TRUE, buffer[0]
    assert_equal Bit::FALSE, buffer[-1]
    buffer[1] = true
    assert_equal "11110", buffer.to_s
    assert_equal "111", buffer.sub_buffer(1, 4).to_s
    assert_equal "10101", BitBuffer.from_string("101").append(BitBuffer.from_string("01")).to_s
    assert_equal BitBuffer.from_string("11110"), buffer
    assert_raises(InvalidArgumentError) { BitBuffer.new(0) }
    assert_raises(IndexOutOfBoundsError) { buffer[6] }
    assert_raises(IndexOutOfBoundsError) { buffer.sub_buffer(2, 1) }
  end

  def test_byte_array_streams
    output = ByteArrayBitOutputStream.new
    [true, false, true, true, false, false, true, true].each { |value| output.write_bit(value) }
    output.write_byte(0xA5)
    output.write_bytes("\x01\x02\x03".b)
    output.flush_bits
    assert_equal "\xB3\xA5\x01\x02\x03".b, output.to_bytes
    assert_equal 40, output.metrics.bits_written
    assert_equal 4, output.metrics.bytes_written
    assert_equal 1, output.metrics.flushes

    input = ByteArrayBitInputStream.new(output.to_bytes)
    assert_equal "10110011", input.read_bits(8).map(&:to_s).join
    assert_equal 0xA5, input.read_byte
    assert_equal "\x01\x02\x03".b, input.read_bytes(3)
    assert_equal 40, input.metrics.bits_read
    assert_equal 4, input.metrics.bytes_read
    assert_equal 0, input.available
    assert_raises(InvalidStateError) { input.read_bit }
    assert_raises(InvalidStateError) { input.read_byte }
  end

  def test_partial_and_misaligned_streams
    output = ByteArrayBitOutputStream.new(1)
    output.write_bit(Bit::TRUE)
    output.write_byte(0xA5)
    output.write_bytes("\x01\x02".b)
    output.write_bit(Bit::TRUE)
    bytes = output.to_bytes
    assert_equal "\xD2\x80\x81\x40".b, bytes
    assert_equal 0, output.metrics.bytes_written
    assert_equal 26, output.metrics.bits_written

    input = ByteArrayBitInputStream.new(bytes)
    assert_equal Bit::TRUE, input.read_bit
    assert_equal 0xA5, input.read_byte
    assert_equal "\x01\x02".b, input.read_bytes(2)
    assert_equal Bit::TRUE, input.read_bit
    input.skip_bits(6)
    assert_raises(InvalidStateError) { input.read_bit }
    assert_raises(InvalidStateError) { input.read_byte }
    assert_raises(InvalidArgumentError) { input.read_bytes(-1) }

    ranged = ByteArrayBitInputStream.new("\x00\xB3\xFF".b, 1, 1)
    assert_equal "\xB3".b, ranged.read_bytes(1)
    assert_raises(IndexOutOfBoundsError) { ByteArrayBitInputStream.new("\x00".b, 2) }
  end

  def test_mock_streams_and_metrics
    input = MockBitInputStream.new("1011000011110001")
    assert_equal Bit::TRUE, input.read_bit
    assert_equal Bit::FALSE, input.read_bit
    assert_equal "11", input.read_bits(2).map(&:to_s).join
    assert_equal 0x0F, input.read_byte
    input.skip_bits(1)
    assert_equal [Bit::FALSE, Bit::FALSE], [input.read_bit, input.read_bit]
    assert_raises(InvalidStateError) { MockBitInputStream.new("").read_byte }
    assert_raises(InvalidArgumentError) { MockBitInputStream.new(nil) }

    output = MockBitOutputStream.new
    output.write_bits([Bit::TRUE, Bit::FALSE, Bit::TRUE])
    output.flush_bits
    assert_equal "10100000", output.bit_string
    assert_equal "10100000", output.to_s
  end

  def test_channel_streams
    sink = StringIO.new(+"".b)
    output = ChannelBitOutputStream.new(sink, 2)
    [true, false, true, true, false, false, true, true].each { |value| output.write_bit(value) }
    output.write_byte(0xA5)
    output.write_bytes("\x01\x02\x03".b)
    output.write_bit(Bit::TRUE)
    output.flush_bits
    assert_equal "\xB3\xA5\x01\x02\x03\x80".b, sink.string
    assert_equal 41, output.metrics.bits_written
    assert_equal 4, output.metrics.bytes_written

    input = ChannelBitInputStream.new(StringIO.new(sink.string), 2)
    assert_equal "10110011", input.read_bits(8).map(&:to_s).join
    assert_equal 0xA5, input.read_byte
    assert_equal "\x01\x02\x03".b, input.read_bytes(3)
    assert_equal Bit::TRUE, input.read_bit
    assert_equal 41, input.metrics.bits_read
    input.skip_bits(7)
    assert_raises(InvalidStateError) { input.read_bit }
    assert_raises(InvalidArgumentError) { input.read_bytes(-1) }
  end

  def test_metrics_and_util_helpers
    metrics = BitStreamMetrics.new
    metrics.record_bit_read
    metrics.record_bits_read(3)
    metrics.record_byte_read
    metrics.record_bytes_read(2)
    metrics.record_bit_write
    metrics.record_bits_written(4)
    metrics.record_byte_write
    metrics.record_bytes_written(2)
    metrics.record_flush
    assert_equal 28, metrics.bits_read
    assert_equal 29, metrics.bits_written
    assert_equal 1, metrics.flushes
    assert_includes metrics.to_s, "bitsRead=28"
    metrics.reset
    assert_equal BitStreamMetrics.new, metrics

    assert_equal(-1, BitUtil.to_signed_64(BitUtil.to_unsigned_64(-1)))
    assert_equal 5, Mix64Util.bounded_int(-1, 10)
    assert_equal 0.0, Mix64Util.unit_double(0)
    assert_in_delta 1.0, Mix64Util.unit_double(-1) + (1.0 / 9_007_199_254_740_992.0), 1e-15
    assert_raises(InvalidArgumentError) { Mix64Util.bounded_int(0, 0) }

    assert_equal 0, ZigZagUtil.zigzag_encode(0)
    assert_equal 1, ZigZagUtil.zigzag_encode(-1)
    assert_equal(-1, ZigZagUtil.zigzag_decode(1))
    assert_raises(InvalidArgumentError) { ZigZagUtil.zigzag_encode(1, 16) }
    assert_equal [0, 1, 2, 3], ZigZagUtil.zigzag_order(2)
    assert_equal [0, 1, 3], ZigZagUtil.zigzag_order(3).first(3)
    assert_raises(InvalidArgumentError) { ZigZagUtil.zigzag_order(0) }

    output = MockBitOutputStream.new
    BitUtil.write_unsigned_long(output, 0b1011, 4)
    BitUtil.write_unsigned_long(output, -(1 << 32), 40)
    input = MockBitInputStream.new(output.bit_string)
    assert_equal 0b1011, BitUtil.read_unsigned_long(input, 4)
    assert_equal BitUtil.to_unsigned_64(-(1 << 32)) & ((1 << 40) - 1), BitUtil.read_unsigned_long(input, 40)
    assert_raises(InvalidArgumentError) { BitUtil.write_unsigned_long(output, 1, -1) }
    assert_raises(InvalidArgumentError) { BitUtil.read_unsigned_long(input, -1) }
  end
end
