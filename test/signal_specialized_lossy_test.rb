# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/dcp/entities/signal"
require_relative "../lib/dcp/entities/specialized"
require_relative "../lib/dcp/entities/lossy"

class SignalSpecializedLossyTest < Minitest::Test
  include DCP

  LONG_MAX = (1 << 63) - 1

  ProgressiveHintStub = Struct.new(:max_quality_layer) do
    def allows_quality_layer?(layer)
      max_quality_layer.negative? || layer <= max_quality_layer
    end
  end

  def assert_close(expected, actual, tolerance)
    assert_equal expected.length, actual.length
    expected.each_with_index do |value, index|
      assert_in_delta value, actual[index], tolerance, "index #{index}"
    end
  end

  def assert_invalid(pattern = nil)
    error = assert_raises(InvalidArgumentError) { yield }
    assert_match(pattern, error.message) if pattern
    error
  end

  def encode(writer)
    output = ByteArrayBitOutputStream.new
    writer.call(output)
    output.to_bytes
  end

  def decode(reader, bytes)
    reader.call(ByteArrayBitInputStream.new(bytes))
  end

  def test_signal_dct_roundtrip_known_flat_and_validation
    flat = [2.0, 2.0, 2.0, 2.0]
    spectrum = DiscreteCosineTransform.forward(flat)
    assert_in_delta 4.0, spectrum[0], 1e-9
    spectrum[1..].each { |value| assert_in_delta 0.0, value, 1e-9 }
    assert_close flat, DiscreteCosineTransform.inverse(spectrum), 1e-9

    signal = Array.new(16) { |index| Math.sin(index * 0.3) + 0.1 * index }
    reconstructed = DiscreteCosineTransform.inverse(DiscreteCosineTransform.forward(signal))
    assert_close signal, reconstructed, 1e-9

    assert_equal [], DiscreteCosineTransform.forward([])
    assert_equal [], DiscreteCosineTransform.inverse([])

    block = Array.new(64) { |index| (index % 17 - 8).to_f }
    coefficients = DiscreteCosineTransform.forward_2d(block, 8)
    assert_close block, DiscreteCosineTransform.inverse_2d(coefficients, 8), 1e-9

    assert_invalid { DiscreteCosineTransform.forward(nil) }
    assert_invalid { DiscreteCosineTransform.inverse(nil) }
    assert_invalid { DiscreteCosineTransform.forward_2d([1.0, 2.0], 2) }
    assert_invalid { DiscreteCosineTransform.forward_2d(nil, 2) }
    assert_invalid { DiscreteCosineTransform.inverse_2d([1.0] * 4, 0) }
  end

  def test_signal_wavelet_double_and_integer_roundtrips
    signals = [
      [0.0, 0.0],
      [1.0, -2.0, 3.5, 0.25, -1.5, 4.0, 2.0, -0.75],
      Array.new(64) { |index| Math.sin(index * 0.21) + 0.1 * index },
      Array.new(18) { |index| (index % 5 - 2).to_f }
    ]
    signals.each do |signal|
      assert_close signal, DiscreteWaveletTransform.haar_inverse(DiscreteWaveletTransform.haar_forward(signal)), 1e-12
      assert_close signal, DiscreteWaveletTransform.lift53_inverse(DiscreteWaveletTransform.lift53_forward(signal)), 1e-10
      assert_close signal, DiscreteWaveletTransform.lift97_inverse(DiscreteWaveletTransform.lift97_forward(signal)), 1e-9
    end
    assert_close [1.5, 1.0], DiscreteWaveletTransform.haar_forward([1.0, 2.0]), 1e-12

    assert_invalid { DiscreteWaveletTransform.haar_forward([1.0, 2.0, 3.0]) }
    assert_invalid { DiscreteWaveletTransform.lift53_forward([1.0, 2.0, 3.0]) }
    assert_invalid { DiscreteWaveletTransform.lift97_forward([1.0, 2.0, 3.0]) }
    assert_invalid { DiscreteWaveletTransform.haar_inverse(nil) }

    values = [1, -2, 3, 7, -5, 0, 12, -8]
    assert_equal values, DiscreteWaveletTransform.haar_inverse_int(DiscreteWaveletTransform.haar_forward_int(values))
    assert_equal values, DiscreteWaveletTransform.lift53_inverse_int(DiscreteWaveletTransform.lift53_forward_int(values))
    boundary = [2_147_483_647, -2_147_483_648, 123_456_789, -987_654_321, 0, 1, -1, 42]
    assert_equal boundary, DiscreteWaveletTransform.haar_inverse_int(DiscreteWaveletTransform.haar_forward_int(boundary))
    assert_equal boundary, DiscreteWaveletTransform.lift53_inverse_int(DiscreteWaveletTransform.lift53_forward_int(boundary))
    assert_invalid { DiscreteWaveletTransform.haar_forward_int([1, 2, 3]) }
    assert_invalid { DiscreteWaveletTransform.lift53_forward_int([1, 2, 3]) }
  end

  def test_signal_fft_and_hadamard
    real = [1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    imaginary = Array.new(8, 0.0)
    FastFourierTransform.forward(real, imaginary)
    8.times do |index|
      assert_in_delta 1.0, real[index], 1e-9
      assert_in_delta 0.0, imaginary[index], 1e-9
    end
    FastFourierTransform.inverse(real, imaginary)
    assert_in_delta 1.0, real[0], 1e-9
    assert_in_delta 0.0, real[1], 1e-9
    assert_in_delta 0.0, real[7], 1e-9
    assert_in_delta 0.0, imaginary[0], 1e-9

    samples_real = [0.25, -0.5, 1.0, 0.75, -0.25, 0.5, 0.0, -1.0]
    samples_imaginary = Array.new(8, 0.0)
    original = samples_real.dup
    FastFourierTransform.forward(samples_real, samples_imaginary)
    FastFourierTransform.inverse(samples_real, samples_imaginary)
    8.times do |index|
      assert_in_delta original[index], samples_real[index], 1e-9
      assert_in_delta 0.0, samples_imaginary[index], 1e-9
    end

    length = 2048
    real = Array.new(length) { |index| Math.sin(0.017 * index) + 0.25 * Math.cos(0.31 * index) }
    imaginary = Array.new(length, 0.0)
    original = real.dup
    FastFourierTransform.forward(real, imaginary)
    FastFourierTransform.inverse(real, imaginary)
    length.times do |index|
      assert_in_delta original[index], real[index], 1e-9
      assert_in_delta 0.0, imaginary[index], 1e-9
    end

    empty_real = []
    empty_imaginary = []
    FastFourierTransform.forward(empty_real, empty_imaginary)
    assert_equal [], empty_real
    assert_invalid { FastFourierTransform.forward([0.0] * 3, [0.0] * 3) }
    assert_invalid { FastFourierTransform.forward([0.0] * 4, [0.0] * 3) }
    assert_invalid { FastFourierTransform.forward(nil, [0.0]) }
    assert_invalid { FastFourierTransform.inverse([0.0], nil) }

    samples = [1.0, -2.0, 0.5, 3.0, 0.25, -1.5, 2.0, 0.0]
    transformed = HadamardTransform.forward(samples)
    assert_close samples, HadamardTransform.inverse(transformed), 1e-9
    assert_close [0.5, 0.5, 0.5, 0.5], HadamardTransform.forward([1.0, 0.0, 0.0, 0.0]), 1e-12
    assert_equal [], HadamardTransform.forward([])
    assert_invalid { HadamardTransform.forward([0.0] * 3) }
    assert_invalid { HadamardTransform.inverse(nil) }
  end

  def test_signal_mdct_overlap_add_fast_and_validation
    block = 16
    frame_length = block * 2
    signal_length = block * 6
    signal = Array.new(signal_length) do |index|
      Math.sin(index * 0.17) + 0.5 * Math.cos(index * 0.071)
    end
    window = ModifiedDiscreteCosineTransform.sine_window(frame_length)
    reconstructed = Array.new(signal_length + frame_length, 0.0)
    start = 0
    while start + frame_length <= signal_length
      frame = Array.new(frame_length) { |index| signal[start + index] * window[index] }
      spectrum = ModifiedDiscreteCosineTransform.forward(frame)
      inverse = ModifiedDiscreteCosineTransform.inverse(spectrum)
      frame_length.times { |index| reconstructed[start + index] += inverse[index] * window[index] }
      start += block
    end
    ((block * 2)...(signal_length - block * 2)).each do |index|
      assert_in_delta signal[index], reconstructed[index], 1e-9
    end

    assert_equal 2, ModifiedDiscreteCosineTransform.forward([1.0, 2.0, 3.0, 4.0]).length
    assert_invalid { ModifiedDiscreteCosineTransform.forward([1.0, 2.0, 3.0]) }
    assert_invalid { ModifiedDiscreteCosineTransform.forward([]) }
    assert_invalid { ModifiedDiscreteCosineTransform.inverse([]) }
    assert_invalid { ModifiedDiscreteCosineTransform.sine_window(0) }
    assert_invalid { ModifiedDiscreteCosineTransform.forward(nil) }

    frame = Array.new(32) { |index| Math.sin(index * 0.19) + 0.3 * Math.cos(index * 0.07) }
    direct = ModifiedDiscreteCosineTransform.forward(frame)
    fast = ModifiedDiscreteCosineTransform.forward_fast(frame)
    assert_close direct, fast, 1e-8
    direct_inverse = ModifiedDiscreteCosineTransform.inverse(direct)
    fast_inverse = ModifiedDiscreteCosineTransform.inverse_fast(fast)
    assert_close direct_inverse, fast_inverse, 1e-8

    non_power_frame = Array.new(12) { |index| index.to_f }
    non_power_direct = ModifiedDiscreteCosineTransform.forward(non_power_frame)
    non_power_fast = ModifiedDiscreteCosineTransform.forward_fast(non_power_frame)
    assert_close non_power_direct, non_power_fast, 1e-9

    expected_window = Array.new(4) { |index| Math.sin((Math::PI / 4) * (index + 0.5)) }
    assert_close expected_window, ModifiedDiscreteCosineTransform.sine_window(4), 1e-12
  end

  def test_specialized_background_value_finder
    frame = Array.new(100, 0)
    frame[10] = 1
    frame[20] = 2
    frame[30] = 2
    data = frame.pack("C*")
    assert_equal 0, BackgroundValueFinder.find_background_value(data)
    assert_equal 97, BackgroundValueFinder.count_background(data, 0)
    assert_equal [10, 20, 30], BackgroundValueFinder.find_foreground_indices(data, 0)
    assert_equal 9, BackgroundValueFinder.find_background_value([7, 7, 9, 9, 9].pack("C*"))
    assert_equal 5, BackgroundValueFinder.find_background_value([5, 5, 5, 9, 9, 9].pack("C*"))
    assert_equal 255, BackgroundValueFinder.find_background_value([255].pack("C*"))
    assert_equal 1, BackgroundValueFinder.count_background([255, 0].pack("C*"), -1)
    assert_equal [], BackgroundValueFinder.find_foreground_indices("".b, 0)
    assert_invalid { BackgroundValueFinder.find_background_value("".b) }
    assert_invalid { BackgroundValueFinder.find_background_value(nil) }
    assert_invalid { BackgroundValueFinder.count_background(nil, 0) }
    assert_invalid { BackgroundValueFinder.find_foreground_indices(nil, 0) }
  end

  def test_specialized_color_format_convertor
    rgb = [255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255, 0, 0, 0, 123, 45, 200].pack("C*")
    ycbcr = ColorFormatConvertor.rgb_to_ycbcr(rgb)
    round_tripped = ColorFormatConvertor.ycbcr_to_rgb(ycbcr)
    rgb.each_byte.with_index do |value, index|
      assert (value - round_tripped.getbyte(index)).abs <= 3
    end
    assert_equal [76, 150, 29, 255, 0, 86].pack("C*"), ColorFormatConvertor.rgb_to_grayscale(rgb)
    assert_equal "".b, ColorFormatConvertor.rgb_to_ycbcr("".b)
    assert_equal "".b, ColorFormatConvertor.ycbcr_to_rgb("".b)
    assert_invalid { ColorFormatConvertor.rgb_to_ycbcr("\x01\x02".b) }
    assert_invalid { ColorFormatConvertor.ycbcr_to_rgb("\x01\x02".b) }
    assert_invalid { ColorFormatConvertor.rgb_to_grayscale("\x01\x02".b) }
    assert_invalid { ColorFormatConvertor.rgb_to_ycbcr(nil) }
  end

  def test_specialized_rolling_hash_and_chunker
    data = Random.new(11).bytes(5000)
    rolling = RollingHash.new(4, 257)
    4.times { |index| rolling.append(data.getbyte(index)) }
    reference = RollingHash.new(4, 257)
    (1...4).each { |index| reference.append(data.getbyte(index)) }
    reference.append(data.getbyte(4))
    rolling.slide(data.getbyte(0), data.getbyte(4))
    assert_equal 4, rolling.window_size
    assert_equal reference.value, rolling.value
    expected = data.getbyte(1) * 257**3 + data.getbyte(2) * 257**2 +
               data.getbyte(3) * 257 + data.getbyte(4)
    assert_equal BitUtil.to_signed_64(expected), rolling.value
    rolling.reset
    assert_equal 0, rolling.value
    assert_invalid { RollingHash.new(0, 257) }
    assert_invalid { RollingHash.new(4, 1) }
    assert_invalid { RollingHash.new(4, 0) }

    chunks = ContentDefinedChunker.chunk(data, 64, 512, 128, 257)
    assert chunks.length > 5
    position = 0
    chunks.each do |chunk|
      assert_equal position, chunk.offset
      assert chunk.length >= 64 && chunk.length <= 512
      position += chunk.length
    end
    assert_equal data.bytesize, position
    assert_equal chunks, ContentDefinedChunker.chunk(data, 64, 512, 128, 257)
    assert_equal [], ContentDefinedChunker.chunk("".b, 64, 512, 128, 1)
    assert_equal [
      ContentDefinedChunker::Chunk.new(0, 1),
      ContentDefinedChunker::Chunk.new(1, 1),
      ContentDefinedChunker::Chunk.new(2, 1)
    ], ContentDefinedChunker.chunk("abc".b, 1, 2, 1, 2)

    assert_invalid { ContentDefinedChunker.chunk(nil, 64, 512, 128, 257) }
    assert_invalid { ContentDefinedChunker.chunk(data, 0, 512, 128, 257) }
    assert_invalid { ContentDefinedChunker.chunk(data, 64, 32, 128, 257) }
    assert_invalid { ContentDefinedChunker.chunk(data, 64, 512, 0, 257) }
    assert_invalid { ContentDefinedChunker.chunk(data, 64, 512, 100, 257) }
    assert_invalid { ContentDefinedChunker.chunk(data, 64, 512, 128, 1) }
  end

  def test_specialized_quadtree_and_event_camera_quadtree
    blocks = Quadtree.partition(16, 16, 4, 16, ->(_block) { true })
    assert_equal 16, blocks.length
    assert_equal 4, blocks[0].size
    assert_equal Quadtree::Block.new(0, 0, 4), blocks[0]
    unsplit = Quadtree.partition(16, 16, 4, 16, ->(_block) { false })
    assert_equal 1, unsplit.length
    assert_equal 16, unsplit[0].size
    refute_equal blocks[0], unsplit[0]

    assert_invalid { Quadtree.partition(0, 16, 4, 16, ->(_b) { true }) }
    assert_invalid { Quadtree.partition(16, 0, 4, 16, ->(_b) { true }) }
    assert_invalid { Quadtree.partition(16, 16, 0, 16, ->(_b) { true }) }
    assert_invalid { Quadtree.partition(16, 16, 8, 4, ->(_b) { true }) }
    assert_invalid { Quadtree.partition(16, 16, 3, 6, ->(_b) { true }) }
    assert_invalid { Quadtree.partition(10, 16, 2, 4, ->(_b) { true }) }
    assert_invalid { Quadtree.partition(16, 16, 4, 16, nil) }

    events = [
      EventCameraQuadtree::Event.new(7, 7, 100, true),
      EventCameraQuadtree::Event.new(1, 2, 50, false),
      EventCameraQuadtree::Event.new(2, 3, 75, true),
      EventCameraQuadtree::Event.new(7, 6, 40, false)
    ]
    result = EventCameraQuadtree.encode(events, 8, 8, 2, 4)
    assert_equal 8, result.width
    assert_equal 8, result.height
    assert_equal 2, result.minimum_block_size
    assert_equal 4, result.maximum_block_size
    assert_equal events.length, result.event_count
    assert result.block_count.positive?
    decoded = EventCameraQuadtree.decode(result)
    assert_equal events.length, decoded.length
    events.each { |event| assert_includes decoded, event }

    read = 0
    result.block_count.times do |block|
      timestamp = 0
      result.block_event_counts[block].times do
        timestamp += result.timestamp_deltas[read]
        assert_equal timestamp, decoded[read].timestamp
        read += 1
      end
    end

    empty = EventCameraQuadtree.encode([], 8, 8, 2, 4)
    assert_equal 0, empty.event_count
    assert_equal [], EventCameraQuadtree.decode(empty)
    assert_equal 4, empty.block_count

    assert_invalid { EventCameraQuadtree.encode(nil, 8, 8, 2, 4) }
    assert_invalid { EventCameraQuadtree.encode([EventCameraQuadtree::Event.new(9, 0, 1, true)], 8, 8, 2, 4) }
    assert_invalid { EventCameraQuadtree.encode([nil], 8, 8, 2, 4) }
    assert_invalid { EventCameraQuadtree.encode([], 8, 8, 3, 6) }
    assert_invalid { EventCameraQuadtree.decode(nil) }
  end

  def test_specialized_intra_predictor
    frame = Array.new(64) { |index| (index % 8) * 20 + (index / 8) * 5 }
    prediction = IntraPredictor.predict(frame, 8, 8, 4, 4, 4, IntraPredictor::PLANAR, 128)
    assert_equal 16, prediction.length
    assert_equal 87, prediction[0]
    assert_equal 0, IntraPredictor::DC
    assert_equal 1, IntraPredictor::PLANAR
    assert_equal 2, IntraPredictor::VERTICAL
    assert_equal 3, IntraPredictor::HORIZONTAL
    assert_equal 4, IntraPredictor::MODE_COUNT

    top_only = IntraPredictor.predict(frame, 8, 8, 0, 4, 2, IntraPredictor::VERTICAL, 128)
    assert_equal [frame[3 * 8 + 0], frame[3 * 8 + 1]] * 2, top_only
    left_only = IntraPredictor.predict(frame, 8, 8, 4, 0, 2, IntraPredictor::HORIZONTAL, 128)
    assert_equal [frame[0 * 8 + 3], frame[0 * 8 + 3], frame[1 * 8 + 3], frame[1 * 8 + 3]], left_only
    assert_equal [128] * 4, IntraPredictor.predict(frame, 8, 8, 0, 0, 2, IntraPredictor::DC, 128)
    assert_equal [77] * 4, IntraPredictor.predict([0] * 4, 2, 2, 0, 0, 2, IntraPredictor::PLANAR, 77)
    assert_equal [0] * 4, IntraPredictor.predict([100] * 4, 2, 2, 0, 0, 2, IntraPredictor::DC, 0)
    clamp_frame = [300, -5, 260, 200]
    clamped = IntraPredictor.predict(clamp_frame, 2, 2, 1, 1, 1, IntraPredictor::PLANAR, 0)
    assert_equal [[0, [255, (clamp_frame[1] + clamp_frame[2]) / 2].min].max], clamped

    assert_invalid { IntraPredictor.predict(nil, 8, 8, 0, 0, 4, IntraPredictor::DC, 0) }
    assert_invalid { IntraPredictor.predict([0] * 4, 2, 2, 1, 0, 2, IntraPredictor::DC, 0) }
    assert_invalid { IntraPredictor.predict([0] * 4, 2, 2, 0, 0, 0, IntraPredictor::DC, 0) }
    assert_invalid { IntraPredictor.predict([0] * 4, 2, 2, 0, 0, 2, 4, 0) }
    assert_invalid { IntraPredictor.predict([0] * 4, 2, 2, 0, 0, 2, -1, 0) }
  end

  def test_specialized_keyframe_decimator
    times = [0.0, 1.0, 2.0, 3.0, 4.0, 5.0]
    linear = Array.new(6) { |value| [value.to_f] }
    linear_keys = KeyframeDecimator.select_keyframes(times, linear, 0.0)
    assert_equal [0, 5], linear_keys
    linear_restored = KeyframeDecimator.reconstruct(times, linear, linear_keys)
    linear.each_with_index { |row, index| assert_in_delta row[0], linear_restored[index][0], 1e-12 }

    curved = [[0.0, 0.0], [1.0, 1.0], [2.0, 2.0], [3.0, 10.0], [4.0, 4.0], [5.0, 5.0]]
    curved_keys = KeyframeDecimator.select_keyframes(times, curved, 0.5)
    assert curved_keys.length >= 2
    assert_equal 0, curved_keys[0]
    assert_equal 5, curved_keys[-1]
    restored = KeyframeDecimator.reconstruct(times, curved, curved_keys)
    curved.each_with_index do |row, index|
      squared = (0...2).sum { |dimension| (row[dimension] - restored[index][dimension])**2 }
      assert Math.sqrt(squared) <= 0.5 + 1e-9
    end

    assert_equal [], KeyframeDecimator.select_keyframes([], [], 0.1)
    assert_equal [0], KeyframeDecimator.select_keyframes([0.0], [[1.0, 2.0]], 0.1)
    assert_equal [[1.0, 2.0]], KeyframeDecimator.reconstruct([0.0], [[1.0, 2.0]], [0])

    assert_invalid { KeyframeDecimator.select_keyframes(nil, [], 0.1) }
    assert_invalid { KeyframeDecimator.select_keyframes([], nil, 0.1) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0, 1.0], [], 0.1) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0, 1.0], [[1.0], [2.0]], -0.1) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0, 1.0], [[1.0], [2.0]], Float::NAN) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0, 1.0], [[1.0], [2.0]], Float::INFINITY) }
    assert_invalid { KeyframeDecimator.select_keyframes([1.0, 0.0], [[1.0], [2.0]], 0.1) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0], [nil], 0.1) }
    assert_invalid { KeyframeDecimator.select_keyframes([0.0], [[1.0, 2.0], [3.0]], 0.1) }
    assert_invalid { KeyframeDecimator.reconstruct(nil, [], []) }
    assert_invalid { KeyframeDecimator.reconstruct([0.0, 1.0], [[1.0], [2.0]], []) }
    assert_invalid { KeyframeDecimator.reconstruct([0.0, 1.0], [[1.0], [2.0]], [0, 2]) }
    assert_invalid { KeyframeDecimator.reconstruct([0.0, 1.0], [[1.0], [2.0]], [1, 0]) }
    assert_invalid { KeyframeDecimator.reconstruct([0.0, 1.0], [[1.0], [2.0]], [-1, 1]) }
  end

  def test_specialized_loop_filter_and_motion_predictor
    frame = Array.new(64) { |index| (index % 8) * 20 + (index / 8) * 5 }
    original = frame.dup
    LoopFilter.deblock(frame, 8, 8, 4, 100)
    assert frame[0] != original[0] || frame[4] != original[4]

    horizontal = [0, 4]
    LoopFilter.deblock(horizontal, 2, 1, 1, 10)
    assert_equal [1, 3], horizontal
    vertical = [0, 4]
    LoopFilter.deblock(vertical, 1, 2, 1, 10)
    assert_equal [1, 3], vertical
    untouched = [0, 100]
    LoopFilter.deblock(untouched, 2, 1, 1, 10)
    assert_equal [0, 100], untouched
    no_threshold = [0, 4]
    LoopFilter.deblock(no_threshold, 2, 1, 1, 0)
    assert_equal [0, 4], no_threshold
    assert_invalid { LoopFilter.deblock(nil, 2, 1, 1, 10) }
    assert_invalid { LoopFilter.deblock([0, 1], 2, 2, 1, 10) }
    assert_invalid { LoopFilter.deblock([0, 1], 2, 1, 0, 10) }

    width = 8
    height = 8
    previous = Array.new(width * height) { |index| ((index % width) * 17 + (index / width) * 31 + (index % width) * (index / width) * 7) & 0xFF }.pack("C*")
    current = Array.new(width * height, 0)
    height.times do |y|
      (2...width).each do |x|
        current[y * width + x] = previous.getbyte(y * width + x - 2)
      end
    end
    current_bytes = current.pack("C*")
    assert_equal [2, 0], MotionPredictor.find_best_translation(previous, current_bytes, width, height, 2)
    prediction = MotionPredictor.predict(previous, width, height, 2, 0)
    assert_equal current_bytes, prediction
    residual_frame = MotionPredictor.residual(previous, current_bytes, width, height, 1, -1)
    assert_equal current_bytes, MotionPredictor.reconstruct(previous, residual_frame, width, height, 1, -1)
    assert_equal [0, 0, 0, 0].pack("C*"), MotionPredictor.predict([0, 1, 2, 3].pack("C*"), 2, 2, 3, 3)
    assert_invalid { MotionPredictor.find_best_translation(nil, current_bytes, width, height, 1) }
    assert_invalid { MotionPredictor.find_best_translation(previous, current_bytes, width, height, -1) }
    assert_invalid { MotionPredictor.predict(previous, width + 1, height, 0, 0) }
    assert_invalid { MotionPredictor.residual(previous, "\x00".b, width, height, 0, 0) }
    assert_invalid { MotionPredictor.reconstruct(nil, current_bytes, width, height, 0, 0) }
  end

  def test_specialized_perceptual_weights_and_predictive_filter
    weights = PerceptualWeights.linear(4, 1.0, 4.0)
    assert_equal 4, weights.size
    assert_in_delta 1.0, weights.weight(0), 1e-9
    assert_in_delta 4.0, weights.weight(3), 1e-9
    assert_in_delta 2.0, weights[1], 1e-9
    assert_close [1.0, 2.0, 3.0, 4.0], weights.to_a, 1e-9
    coefficients = [10.0, 5.0, -2.0, 1.0]
    weighted = weights.apply(coefficients)
    assert_close coefficients, weights.inverse(weighted), 1e-9
    assert weights.masking_threshold(3, 8.0) < weights.masking_threshold(0, 8.0)
    assert_in_delta 8.0, weights.masking_threshold(0, 8.0), 1e-12
    assert_in_delta 2.5, PerceptualWeights.linear(1, 2.5, 9.0).weight(0), 1e-12
    assert_raises(IndexOutOfBoundsError) { weights.weight(4) }
    assert_raises(IndexOutOfBoundsError) { weights.weight(-1) }
    assert_invalid { PerceptualWeights.new([]) }
    assert_invalid { PerceptualWeights.new(nil) }
    assert_invalid { PerceptualWeights.new([1.0, 0.0]) }
    assert_invalid { PerceptualWeights.new([1.0, -2.0]) }
    assert_invalid { PerceptualWeights.new([1.0, Float::INFINITY]) }
    assert_invalid { PerceptualWeights.new([1.0, Float::NAN]) }
    assert_invalid { PerceptualWeights.linear(0, 1.0, 4.0) }
    assert_invalid { PerceptualWeights.linear(4, 0.0, 4.0) }
    assert_invalid { PerceptualWeights.linear(4, 1.0, Float::INFINITY) }
    assert_invalid { weights.apply(nil) }
    assert_invalid { weights.apply([1.0]) }
    assert_invalid { weights.inverse(nil) }
    assert_invalid { weights.inverse([1.0, 2.0]) }

    assert_equal 0, PredictiveFilter::NONE
    assert_equal 1, PredictiveFilter::SUB
    assert_equal 2, PredictiveFilter::UP
    assert_equal 3, PredictiveFilter::AVERAGE
    assert_equal 4, PredictiveFilter::PAETH
    (0..4).each do |filter_mode|
      (0...256).step(37) do |left|
        (0...256).step(41) do |up|
          up_left = (left + up) / 2
          encoded = PredictiveFilter.encode(filter_mode, 173, left, up, up_left)
          assert_equal 173, PredictiveFilter.decode(filter_mode, encoded, left, up, up_left)
        end
      end
    end
    assert_equal 0, PredictiveFilter.predict(PredictiveFilter::NONE, 5, 7, 9)
    assert_equal 5, PredictiveFilter.predict(PredictiveFilter::SUB, 5, 7, 9)
    assert_equal 7, PredictiveFilter.predict(PredictiveFilter::UP, 5, 7, 9)
    assert_equal 6, PredictiveFilter.predict(PredictiveFilter::AVERAGE, 5, 7, 9)
    assert_equal 15, PredictiveFilter.paeth(10, 20, 15)
    assert_equal 10, PredictiveFilter.paeth(10, 20, 20)
    assert_equal 20, PredictiveFilter.paeth(10, 20, 5)
    assert_equal 0x7FFFFFFF, PredictiveFilter.predict(PredictiveFilter::AVERAGE, -1, 0, 0)
    assert_equal 254, PredictiveFilter.encode(PredictiveFilter::SUB, 3, 5, 0, 0)
    assert_equal 3, PredictiveFilter.decode(PredictiveFilter::SUB, 254, 5, 0, 0)
    assert_invalid { PredictiveFilter.predict(5, 0, 0, 0) }
    assert_invalid { PredictiveFilter.encode(-1, 0, 0, 0, 0) }
    assert_invalid { PredictiveFilter.decode(99, 0, 0, 0, 0) }
  end

  def test_specialized_shape_binner_symplectic_and_wave_generator
    values = [0, 5, 9, 10, 15, 20, -5, 25]
    histogram = ShapeBinner.bin(values, 0, 20, 4)
    assert_equal [3, 2, 1, 2], histogram
    assert_equal histogram, ShapeBinner.bin_values(values, 0, 20, 4)
    assert_equal [1, 0, 0], ShapeBinner.bin([5], 5, 5, 3)
    assert_equal [0, 0], ShapeBinner.bin([], 0, 10, 2)
    assert_equal [1], ShapeBinner.bin([10], 0, 10, 1)
    assert_invalid { ShapeBinner.bin(nil, 0, 20, 4) }
    assert_invalid { ShapeBinner.bin(values, 0, 20, 0) }
    assert_invalid { ShapeBinner.bin(values, 10, 0, 4) }

    harmonic = ->(_step, dimension, positions) { -positions[dimension].to_f }
    orbit = SymplecticIntegrator.simulate([1.0, 0.0], [0.0, 1.0], 2000, 0.01, harmonic)
    assert orbit.initial_energy.positive?
    assert (orbit.final_energy - orbit.initial_energy).abs / orbit.initial_energy < 0.05
    free = Object.new
    def free.accelerate(_step, _dimension, _positions)
      0.0
    end
    inertial = SymplecticIntegrator.simulate([0.0, 0.0], [1.0, 2.0], 100, 0.1, free)
    assert_in_delta inertial.initial_momentum, inertial.final_momentum, 1e-12
    assert_close [10.0, 20.0], inertial.positions, 1e-12
    assert_close [1.0, 2.0], inertial.velocities, 1e-12
    assert_in_delta 2.5, inertial.initial_energy, 1e-12
    assert_invalid { SymplecticIntegrator.simulate(nil, [0.0], 1, 0.1, harmonic) }
    assert_invalid { SymplecticIntegrator.simulate([0.0], nil, 1, 0.1, harmonic) }
    assert_invalid { SymplecticIntegrator.simulate([0.0], [0.0, 0.0], 1, 0.1, harmonic) }
    assert_invalid { SymplecticIntegrator.simulate([0.0], [0.0], -1, 0.1, harmonic) }
    assert_invalid { SymplecticIntegrator.simulate([0.0], [0.0], 1, 0.0, harmonic) }
    assert_invalid { SymplecticIntegrator.simulate([0.0], [0.0], 1, Float::INFINITY, harmonic) }
    assert_invalid { SymplecticIntegrator.simulate([0.0], [0.0], 1, 0.1, nil) }

    sine = WaveGenerator.generate_sine(8, 1.0, 8.0, 1.0)
    assert_close Array.new(8) { |index| Math.sin(2.0 * Math::PI * index / 8.0) }, sine, 1e-9
    square = WaveGenerator.generate_square(8, 1.0, 8.0, 1.0)
    assert_equal 1.0, square[0]
    assert_equal 1.0, square[3]
    assert_equal(-1.0, square[4])
    triangle = WaveGenerator.generate_triangle(8, 1.0, 8.0, 1.0)
    assert_in_delta(-1.0, triangle[0], 1e-9)
    assert_in_delta 0.0, triangle[2], 1e-9
    assert_in_delta 1.0, triangle[4], 1e-9
    assert_equal [], WaveGenerator.generate_sine(0, 1.0, 8.0, 1.0)
    assert_invalid { WaveGenerator.generate_sine(-1, 1.0, 8.0, 1.0) }
    assert_invalid { WaveGenerator.generate_sine(4, 1.0, 0.0, 1.0) }
    assert_invalid { WaveGenerator.generate_square(4, 1.0, Float::INFINITY, 1.0) }
    assert_invalid { WaveGenerator.generate_triangle(4, Float::NAN, 8.0, 1.0) }
    assert_invalid { WaveGenerator.generate_triangle(4, Float::INFINITY, 8.0, 1.0) }
  end

  def test_specialized_time_series_and_xor_rollback
    values = [1000, 1100, 1210, 1330, 1450, 1700, 1800, 1800, 1950]
    expected = [1000, 100, 10, 10, 0, 130, -150, -100, 150]
    encoded = TimeSeriesCodec.delta_of_delta(values)
    assert_equal expected, encoded
    assert_equal values, TimeSeriesCodec.inverse_delta_of_delta(encoded)
    assert_equal [], TimeSeriesCodec.delta_of_delta([])
    assert_equal [], TimeSeriesCodec.inverse_delta_of_delta([])
    assert_equal [1000], TimeSeriesCodec.delta_of_delta([1000])
    assert_equal [1000], TimeSeriesCodec.inverse_delta_of_delta([1000])
    wrapping = [0, LONG_MAX, -(1 << 63)]
    assert_equal wrapping, TimeSeriesCodec.inverse_delta_of_delta(TimeSeriesCodec.delta_of_delta(wrapping))

    raw = encode(->(output) { TimeSeriesCodec.write_delta_of_delta(output, values) })
    assert_equal 76, raw.bytesize
    assert_equal values, TimeSeriesCodec.read_delta_of_delta(ByteArrayBitInputStream.new(raw))
    expected_payload = [9].pack("N") + expected.map { |value| ZigZagUtil.zigzag_encode(value) }.pack("Q>*")
    assert_equal expected_payload, raw
    empty_raw = encode(->(output) { TimeSeriesCodec.write_delta_of_delta(output, []) })
    assert_equal [], TimeSeriesCodec.read_delta_of_delta(ByteArrayBitInputStream.new(empty_raw))

    doubles = [0.0, -0.0, 1.5, 1.5, Math::PI, -Math::E, 5e-324, 1.7976931348623157e308,
               Float::INFINITY, -Float::INFINITY, Float::NAN, 42.0, 42.0]
    raw_doubles = encode(->(output) { TimeSeriesCodec.write_xor_doubles(output, doubles) })
    decoded = TimeSeriesCodec.read_xor_doubles(ByteArrayBitInputStream.new(raw_doubles))
    assert_equal doubles.length, decoded.length
    doubles.each_with_index do |original, index|
      original_bits = [original].pack("G").unpack1("Q>")
      restored_bits = [decoded[index]].pack("G").unpack1("Q>")
      assert_equal original_bits, restored_bits, "index #{index}"
    end
    empty_doubles = encode(->(output) { TimeSeriesCodec.write_xor_doubles(output, []) })
    assert_equal 4, empty_doubles.bytesize
    assert_equal [], TimeSeriesCodec.read_xor_doubles(ByteArrayBitInputStream.new(empty_doubles))
    assert_invalid { TimeSeriesCodec.write_xor_doubles(ByteArrayBitOutputStream.new, nil) }
    assert_invalid { TimeSeriesCodec.delta_of_delta(nil) }
    assert_invalid { TimeSeriesCodec.inverse_delta_of_delta(nil) }

    malformed = ByteArrayBitOutputStream.new
    BitUtil.write_unsigned_long(malformed, 0xFFFFFFFF, 32)
    assert_invalid { TimeSeriesCodec.read_delta_of_delta(ByteArrayBitInputStream.new(malformed.to_bytes)) }
    assert_invalid { TimeSeriesCodec.read_xor_doubles(ByteArrayBitInputStream.new(malformed.to_bytes)) }

    invalid_window = ByteArrayBitOutputStream.new
    BitUtil.write_unsigned_long(invalid_window, 2, 32)
    BitUtil.write_unsigned_long(invalid_window, 0, 64)
    invalid_window.write_bit(Bit::TRUE)
    BitUtil.write_unsigned_long(invalid_window, 63, 6)
    BitUtil.write_unsigned_long(invalid_window, 63, 6)
    invalid_window.flush_bits
    assert_invalid { TimeSeriesCodec.read_xor_doubles(ByteArrayBitInputStream.new(invalid_window.to_bytes)) }

    golden = encode(->(output) { TimeSeriesCodec.write_xor_doubles(output, [1.0, 1.0]) })
    assert_equal 13, golden.bytesize
    assert_equal [2].pack("N"), golden[0, 4]
    assert_equal [1.0].pack("G"), golden[4, 8]
    assert_equal 0, golden.getbyte(12) & 0x80

    base = [1, 2, 3, 4].pack("C*")
    current = [1, 9, 3, 8].pack("C*")
    difference = XorRollbackDelta.delta(base, current)
    assert_equal current, XorRollbackDelta.apply(base, difference)
    assert_equal base, XorRollbackDelta.apply(current, difference)
    assert_equal "".b, XorRollbackDelta.delta("".b, "".b)
    assert_equal "".b, XorRollbackDelta.apply("".b, "".b)
    assert_invalid { XorRollbackDelta.delta(nil, base) }
    assert_invalid { XorRollbackDelta.delta(base, nil) }
    assert_invalid { XorRollbackDelta.delta(base, "\x00\x00".b) }
    assert_invalid { XorRollbackDelta.apply(base, nil) }
    assert_invalid { XorRollbackDelta.apply(nil, base) }
    assert_invalid { XorRollbackDelta.apply(base, "\x00\x00\x00".b) }
  end

  def test_lossy_dimensional_sampler_and_eigenvalue_sampler
    points = [[1.0, 2.0, 3.0], [4.0, 5.0, 6.0], [7.0, 8.0, 9.0]]
    sampled = DimensionalSampler.sample(points, [0, 2])
    assert_equal [[1.0, 3.0], [4.0, 6.0], [7.0, 9.0]], sampled
    encoded = encode(->(out) { DimensionalSampler.write_to(out, points, [0, 2]) })
    assert_equal sampled, DimensionalSampler.read_from(ByteArrayBitInputStream.new(encoded))
    assert_equal [0, 2], DimensionalSampler.read_dimensions(ByteArrayBitInputStream.new(encoded))
    assert_equal [1.0, 3.0, 4.0, 6.0, 7.0, 9.0], DimensionalSampler.flatten(sampled)
    assert_equal [], DimensionalSampler.flatten([])
    assert_equal [], DimensionalSampler.sample([], [0, 1])
    assert_equal [[]], DimensionalSampler.sample([[1.0, 2.0]], [])
    assert_invalid { DimensionalSampler.sample(points, [-1]) }
    assert_invalid { DimensionalSampler.sample(points, [3]) }
    assert_invalid { DimensionalSampler.sample(nil, [0]) }
    assert_invalid { DimensionalSampler.sample([[1.0], nil], [0]) }
    assert_invalid { DimensionalSampler.flatten([[1.0, 2.0], [3.0]]) }
    bad_rows = encode(->(out) {
      BitStreamCodecSupport.write_int(out, -1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 0)
    })
    assert_invalid { DimensionalSampler.read_from(ByteArrayBitInputStream.new(bad_rows)) }
    bad_columns = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, -1)
    })
    assert_invalid { DimensionalSampler.read_from(ByteArrayBitInputStream.new(bad_columns)) }
    assert_invalid { DimensionalSampler.read_dimensions(ByteArrayBitInputStream.new(bad_columns)) }

    data = [[0.0, 0.0], [1.0, 2.0], [2.0, 4.0], [3.0, 6.0], [4.0, 8.0]]
    sampled_data = EigenvalueSampler.sample(data, 1)
    assert_equal data.length, sampled_data.length
    data.each_with_index do |expected_row, row|
      assert_in_delta expected_row[0], sampled_data[row][0], 1e-5
      assert_in_delta expected_row[1], sampled_data[row][1], 1e-5
    end
    encoded = encode(->(out) { EigenvalueSampler.write_to(out, data, 2) })
    decoded = EigenvalueSampler.read_from(ByteArrayBitInputStream.new(encoded))
    data.each_with_index do |expected_row, row|
      assert_in_delta expected_row[0], decoded[row][0], 1e-5
      assert_in_delta expected_row[1], decoded[row][1], 1e-5
    end
    assert_equal Array.new(data.length) { [2.0, 4.0] }, EigenvalueSampler.sample(data, 0)
    empty_encoded = encode(->(out) { EigenvalueSampler.write_to(out, [], 1) })
    assert_equal [], EigenvalueSampler.read_from(ByteArrayBitInputStream.new(empty_encoded))
    assert_invalid { EigenvalueSampler.sample(nil, 1) }
    assert_invalid { EigenvalueSampler.sample([[]], 0) }
    assert_invalid { EigenvalueSampler.sample(data, -1) }
    assert_invalid { EigenvalueSampler.sample(data, 3) }
    assert_invalid { EigenvalueSampler.sample([[1.0, 2.0], [3.0]], 1) }
    bad_header = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 0)
      BitStreamCodecSupport.write_int(out, 1)
    })
    assert_invalid { EigenvalueSampler.read_from(ByteArrayBitInputStream.new(bad_header)) }
    bad_mean = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 2)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { EigenvalueSampler.read_from(ByteArrayBitInputStream.new(bad_mean)) }
  end

  def test_lossy_hyper_log_log_and_bloom_filter
    sketch = HyperLogLog.new(12)
    5000.times { |value| sketch.add(value) }
    estimate = sketch.estimate
    assert estimate > 4000.0 && estimate < 6000.0
    encoded = encode(->(out) { sketch.write_to(out) })
    decoded = HyperLogLog.read_from(ByteArrayBitInputStream.new(encoded))
    assert (estimate - decoded.estimate).abs <= 0.5
    assert_equal sketch.registers, decoded.registers
    assert_equal 1 << 12, decoded.registers.bytesize
    assert_equal 0.0, HyperLogLog.new(4).estimate
    small = HyperLogLog.new(4)
    100.times { |value| small.add(value) }
    assert small.estimate.positive?
    assert_invalid { HyperLogLog.new(3) }
    assert_invalid { HyperLogLog.new(17) }
    invalid_precision = encode(->(out) { BitStreamCodecSupport.write_unsigned(out, 3, 16) })
    assert_invalid { HyperLogLog.read_from(ByteArrayBitInputStream.new(invalid_precision)) }

    bloom = BloomFilterQuantizer.new(2048, 5)
    100.times { |value| bloom.add(value) }
    100.times { |value| assert bloom.might_contain?(value) }
    false_positives = (1000...2000).count { |value| bloom.might_contain?(value) }
    assert false_positives < 50
    encoded = encode(->(out) { bloom.write_to(out) })
    decoded = BloomFilterQuantizer.read_from(ByteArrayBitInputStream.new(encoded))
    100.times { |value| assert decoded.might_contain?(value) }
    assert_equal bloom.bits, decoded.bits
    assert_equal (2048 + 7) / 8, decoded.bits.bytesize
    assert_equal 2048, decoded.bit_count
    assert_equal 5, decoded.hash_count
    assert_equal "\x00".b, BloomFilterQuantizer.new(1, 1).bits
    assert_invalid { BloomFilterQuantizer.new(0, 1) }
    assert_invalid { BloomFilterQuantizer.new(1, 0) }
    bad_bits = encode(->(out) {
      BitStreamCodecSupport.write_unsigned(out, 0, 32)
      BitStreamCodecSupport.write_unsigned(out, 1, 32)
    })
    assert_invalid { BloomFilterQuantizer.read_from(ByteArrayBitInputStream.new(bad_bits)) }
    bad_hash = encode(->(out) {
      BitStreamCodecSupport.write_unsigned(out, 1, 32)
      BitStreamCodecSupport.write_unsigned(out, 2_147_483_648, 32)
    })
    assert_invalid { BloomFilterQuantizer.read_from(ByteArrayBitInputStream.new(bad_hash)) }
  end

  def test_lossy_range_and_transformers
    values = [-10.0, -1.0, 0.0, 5.0, 10.0]
    encoded = encode(->(out) { DynamicRangeTransformer.write_to(out, values, 8) })
    decoded = DynamicRangeTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    values.each_with_index { |value, index| assert (value - decoded[index]).abs <= 20.0 / 255.0 + 0.01 }
    empty_encoded = encode(->(out) { DynamicRangeTransformer.write_to(out, [], 8) })
    assert_equal [], DynamicRangeTransformer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    constant_encoded = encode(->(out) { DynamicRangeTransformer.write_to(out, [3.5, 3.5], 16) })
    assert_equal [3.5, 3.5], DynamicRangeTransformer.read_from(ByteArrayBitInputStream.new(constant_encoded))
    assert_invalid { DynamicRangeTransformer.write_to(ByteArrayBitOutputStream.new, values, 0) }
    assert_invalid { DynamicRangeTransformer.write_to(ByteArrayBitOutputStream.new, values, 33) }
    assert_invalid { DynamicRangeTransformer.write_to(ByteArrayBitOutputStream.new, [1.0, Float::NAN], 8) }
    assert_invalid { DynamicRangeTransformer.write_to(ByteArrayBitOutputStream.new, [1.0, Float::INFINITY], 8) }
    assert_invalid { DynamicRangeTransformer.write_to(ByteArrayBitOutputStream.new, nil, 8) }
    bad_bits = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 0)
      BitStreamCodecSupport.write_int(out, 33)
      BitStreamCodecSupport.write_double(out, 0.0)
      BitStreamCodecSupport.write_double(out, 1.0)
    })
    assert_invalid { DynamicRangeTransformer.read_from(ByteArrayBitInputStream.new(bad_bits)) }

    values = [1.5, 2.0, 10.0, 9.5, 100.0]
    deltas = DifferentialTransformer.transform(values)
    assert_in_delta 1.5, deltas[0], 1e-12
    assert_in_delta 0.5, deltas[1], 1e-12
    assert_in_delta(-0.5, deltas[3], 1e-12)
    assert_equal values, DifferentialTransformer.inverse(deltas)
    encoded = encode(->(out) { DifferentialTransformer.write_to(out, values) })
    assert_equal values, DifferentialTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    assert_equal [], DifferentialTransformer.transform([])
    assert_equal [], DifferentialTransformer.inverse([])
    assert_invalid { DifferentialTransformer.transform(nil) }
    assert_invalid { DifferentialTransformer.inverse(nil) }

    values = [0.001, 0.01, 0.1, 1.0, 10.0, 100.0, 1000.0]
    encoded = encode(->(out) { ExponentialRangeTransformer.write_to(out, values, 12) })
    decoded = ExponentialRangeTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    values.each_with_index { |value, index| assert (decoded[index] - value).abs / value < 0.02 }
    empty_encoded = encode(->(out) { ExponentialRangeTransformer.write_to(out, [], 8) })
    assert_equal [], ExponentialRangeTransformer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    [0.0, -1.0, Float::NAN, Float::INFINITY].each do |invalid|
      assert_invalid { ExponentialRangeTransformer.write_to(ByteArrayBitOutputStream.new, [invalid], 8) }
    end
    assert_invalid { ExponentialRangeTransformer.write_to(ByteArrayBitOutputStream.new, [1.0], 0) }
    assert_invalid { ExponentialRangeTransformer.write_to(ByteArrayBitOutputStream.new, [1.0], 33) }
    assert_invalid { ExponentialRangeTransformer.write_to(ByteArrayBitOutputStream.new, nil, 8) }
    bad_header = encode(->(out) {
      BitStreamCodecSupport.write_int(out, -1)
      BitStreamCodecSupport.write_int(out, 8)
      BitStreamCodecSupport.write_double(out, 0.0)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { ExponentialRangeTransformer.read_from(ByteArrayBitInputStream.new(bad_header)) }

    values = [0.0, 0.5, 1.0, 100.0, 100.5, 101.0]
    encoded = encode(->(out) { ClusteringTransformer.write_to(out, values, 2, 10) })
    decoded = ClusteringTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    assert_equal values.length, decoded.length
    decoded[0, 3].each { |value| assert (value - 0.5).abs <= 1.0 }
    decoded[3, 3].each { |value| assert (value - 100.5).abs <= 1.0 }
    one_cluster = encode(->(out) { ClusteringTransformer.write_to(out, [0.0, 2.0], 1, 0) })
    assert_equal [1.0, 1.0], ClusteringTransformer.read_from(ByteArrayBitInputStream.new(one_cluster))
    empty_encoded = encode(->(out) { ClusteringTransformer.write_to(out, [], 4, 3) })
    assert_equal [], ClusteringTransformer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    multi = encode(->(out) { ClusteringTransformer.write_to(out, [0.0, 1.0, 2.0, 9.0, 10.0, 11.0], 256, 2) })
    assert_equal 6, ClusteringTransformer.read_from(ByteArrayBitInputStream.new(multi)).length
    assert_invalid { ClusteringTransformer.write_to(ByteArrayBitOutputStream.new, values, 0, 1) }
    assert_invalid { ClusteringTransformer.write_to(ByteArrayBitOutputStream.new, values, 257, 1) }
    assert_invalid { ClusteringTransformer.write_to(ByteArrayBitOutputStream.new, values, 2, -1) }
    assert_invalid { ClusteringTransformer.write_to(ByteArrayBitOutputStream.new, nil, 2, 1) }
    bad_header = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 9)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { ClusteringTransformer.read_from(ByteArrayBitInputStream.new(bad_header)) }

    values = [0.1, 1.2, 2.4]
    encoded = encode(->(out) { BandingTransformer.write_to(out, values, 1.0) })
    decoded = BandingTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    values.each_with_index { |value, index| assert (decoded[index] - value).abs <= 0.5 }
    empty_encoded = encode(->(out) { BandingTransformer.write_to(out, [], 1.0) })
    assert_equal [], BandingTransformer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    negative = encode(->(out) { BandingTransformer.write_to(out, [-1.0, 0.0], 0.5) })
    assert_equal 2, BandingTransformer.read_from(ByteArrayBitInputStream.new(negative)).length
    [0.0, -1.0, Float::NAN, Float::INFINITY].each do |invalid_width|
      assert_invalid { BandingTransformer.write_to(ByteArrayBitOutputStream.new, values, invalid_width) }
    end
    assert_invalid { BandingTransformer.write_to(ByteArrayBitOutputStream.new, nil, 1.0) }
    bad_header = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_double(out, 0.0)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { BandingTransformer.read_from(ByteArrayBitInputStream.new(bad_header)) }
  end

  def test_lossy_scalar_quantizer_and_vector_quantizer
    assert_equal 2, ScalarQuantizer.quantize(1.0, 0.5)
    assert_equal(-2, ScalarQuantizer.quantize(-1.0, 0.5))
    assert_equal(-2, ScalarQuantizer.quantize(-1.25, 0.5))
    assert_equal 3, ScalarQuantizer.quantize(1.25, 0.5)
    assert_equal 1.5, ScalarQuantizer.dequantize(3, 0.5)
    assert_equal [-2, 1, 5], ScalarQuantizer.quantize([-1.2, 0.3, 2.7], 0.5)
    assert_equal [-1.0, 0.5, 2.5], ScalarQuantizer.dequantize([-2, 1, 5], 0.5)
    assert_equal [-1.0, 1.5], ScalarQuantizer.dequantize("\xFE\x03".b, 0.5)
    assert_equal [-1.0, 1.5], ScalarQuantizer.dequantize_bytes("\xFE\x03".b, 0.5)
    assert_equal [-1.0, 0.5], ScalarQuantizer.dequantize_values([-2, 1], 0.5)
    assert_equal [1, -1], ScalarQuantizer.quantize_values([1.0, -1.0], 1.0)
    dequantized = ScalarQuantizer.dequantize(ScalarQuantizer.quantize([-1.2, 0.3, 2.7], 0.5), 0.5)
    [-1.2, 0.3, 2.7].each_with_index do |value, index|
      assert (dequantized[index] - value).abs <= 0.25 + 1e-9
    end
    encoded = encode(->(out) { ScalarQuantizer.write_to(out, [-1.2, 0.3, 2.7], 0.5) })
    decoded = ScalarQuantizer.read_from(ByteArrayBitInputStream.new(encoded))
    [-1.2, 0.3, 2.7].each_with_index do |value, index|
      assert (decoded[index] - value).abs <= 0.25 + 1e-9
    end
    wire = MockBitOutputStream.new
    ScalarQuantizer.write_to(wire, [-1.0], 1.0)
    bits = wire.bit_string
    assert_equal 128, bits.length
    assert_equal "0" * 31 + "1", bits[0, 32]
    assert_equal format("%064b", 0x3FF0000000000000), bits[32, 64]
    assert_equal "1" + "0" * 30 + "1", bits[96, 32]
    assert_invalid { ScalarQuantizer.quantize(Float::NAN, 1.0) }
    assert_invalid { ScalarQuantizer.quantize(Float::INFINITY, 1.0) }
    assert_invalid { ScalarQuantizer.quantize(2_147_483_648.0, 1.0) }
    assert_invalid { ScalarQuantizer.quantize([1.0], 0.0) }
    [0.0, -1.0, Float::NAN, Float::INFINITY].each do |step|
      assert_invalid { ScalarQuantizer.quantize(1.0, step) }
      assert_invalid { ScalarQuantizer.dequantize(1, step) }
    end
    assert_invalid { ScalarQuantizer.quantize(nil, 1.0) }
    assert_invalid { ScalarQuantizer.dequantize(nil, 1.0) }
    bad_header = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { ScalarQuantizer.read_from(ByteArrayBitInputStream.new(bad_header)) }

    vectors = [[0.0, 0.0], [1.0, 0.0], [10.0, 10.0], [11.0, 10.0]]
    encoded = encode(->(out) { VectorQuantizer.write_to(out, vectors, 2, 10) })
    decoded = VectorQuantizer.read_from(ByteArrayBitInputStream.new(encoded))
    assert_equal 4, decoded.length
    vectors.each_with_index do |original, row|
      dx = decoded[row][0] - original[0]
      dy = decoded[row][1] - original[1]
      assert Math.sqrt(dx * dx + dy * dy) < 2.0
    end
    empty_encoded = encode(->(out) { VectorQuantizer.write_to(out, [], 2, 1) })
    assert_equal [], VectorQuantizer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    refute_equal "".b, encode(->(out) { VectorQuantizer.write_to(out, [[1.0]], 1, 0) })
    one = encode(->(out) { VectorQuantizer.write_to(out, [[1.0, 2.0], [3.0, 4.0]], 1, 1) })
    assert_equal [[2.0, 3.0], [2.0, 3.0]], VectorQuantizer.read_from(ByteArrayBitInputStream.new(one))
    assert_invalid { VectorQuantizer.write_to(ByteArrayBitOutputStream.new, nil, 2, 1) }
    assert_invalid { VectorQuantizer.write_to(ByteArrayBitOutputStream.new, [[]], 2, 1) }
    assert_invalid { VectorQuantizer.write_to(ByteArrayBitOutputStream.new, [[1.0]], 0, 1) }
    assert_invalid { VectorQuantizer.write_to(ByteArrayBitOutputStream.new, [[1.0]], 257, 1) }
    assert_invalid { VectorQuantizer.write_to(ByteArrayBitOutputStream.new, [[1.0]], 1, -1) }
    assert_invalid { VectorQuantizer.write_to(ByteArrayBitOutputStream.new, [[1.0, 2.0], [3.0]], 1, 0) }
    bad_bits = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 9)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { VectorQuantizer.read_from(ByteArrayBitInputStream.new(bad_bits)) }
  end

  def test_lossy_fractal_periodic_polynomial_and_regression
    linear = Array.new(11) { |index| index * 2.0 }
    encoded = encode(->(out) { FractalTransformer.write_to(out, linear, 2) })
    fractal = FractalTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    linear.each_with_index { |value, index| assert_in_delta value, fractal[index], 1e-9 }
    empty_encoded = encode(->(out) { FractalTransformer.write_to(out, [], 3) })
    assert_equal [], FractalTransformer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    strided = encode(->(out) { FractalTransformer.write_to(out, [1.0, 2.0, 3.0], 5) })
    assert_equal [1.0, 1.0, 1.0], FractalTransformer.read_from(ByteArrayBitInputStream.new(strided))
    assert_invalid { FractalTransformer.write_to(ByteArrayBitOutputStream.new, [1.0], 0) }
    assert_invalid { FractalTransformer.write_to(ByteArrayBitOutputStream.new, nil, 1) }
    malformed = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 3)
      BitStreamCodecSupport.write_int(out, 2)
      BitStreamCodecSupport.write_int(out, 0)
    })
    assert_invalid { FractalTransformer.read_from(ByteArrayBitInputStream.new(malformed)) }

    pattern = [1.0, 2.0, 3.0]
    periodic = Array.new(12) { |index| pattern[index % 3] }
    encoded = encode(->(out) { PeriodicWaveTransformer.write_to(out, periodic, 3) })
    reconstructed = PeriodicWaveTransformer.read_from(ByteArrayBitInputStream.new(encoded))
    periodic.each_with_index { |value, index| assert_in_delta value, reconstructed[index], 1e-9 }
    empty_encoded = encode(->(out) { PeriodicWaveTransformer.write_to(out, [], 2) })
    assert_equal [], PeriodicWaveTransformer.read_from(ByteArrayBitInputStream.new(empty_encoded))
    shorter = encode(->(out) { PeriodicWaveTransformer.write_to(out, [5.0], 3) })
    assert_equal [5.0], PeriodicWaveTransformer.read_from(ByteArrayBitInputStream.new(shorter))
    [0, 65_537].each do |invalid_period|
      assert_invalid { PeriodicWaveTransformer.write_to(ByteArrayBitOutputStream.new, periodic, invalid_period) }
    end
    assert_invalid { PeriodicWaveTransformer.write_to(ByteArrayBitOutputStream.new, nil, 3) }
    malformed = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 2)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { PeriodicWaveTransformer.read_from(ByteArrayBitInputStream.new(malformed)) }

    linear = Array.new(20) { |index| 3.0 + 2.0 * index }
    quadratic = Array.new(20) { |index| 1.0 + 2.0 * index + 0.5 * index * index }
    constant = [7.0] * 4
    linear_decoded = decode(->(in_stream) { PolynomialEquationQuantizer.read_from(in_stream) },
                            encode(->(out) { PolynomialEquationQuantizer.write_to(out, linear, 1) }))
    linear.each_with_index { |value, index| assert (linear_decoded[index] - value).abs <= 1e-6 }
    quadratic_decoded = decode(->(in_stream) { PolynomialEquationQuantizer.read_from(in_stream) },
                               encode(->(out) { PolynomialEquationQuantizer.write_to(out, quadratic, 2) }))
    quadratic.each_with_index { |value, index| assert (quadratic_decoded[index] - value).abs <= 1e-5 }
    constant_decoded = decode(->(in_stream) { PolynomialEquationQuantizer.read_from(in_stream) },
                              encode(->(out) { PolynomialEquationQuantizer.write_to(out, constant, 0) }))
    assert_equal [7.0, 7.0, 7.0, 7.0], constant_decoded
    empty_poly = decode(->(in_stream) { PolynomialEquationQuantizer.read_from(in_stream) },
                        encode(->(out) { PolynomialEquationQuantizer.write_to(out, [], 3) }))
    assert_equal [], empty_poly
    regression_decoded = decode(->(in_stream) { RegressionTransformer.read_from(in_stream) },
                                encode(->(out) { RegressionTransformer.write_to(out, linear) }))
    linear.each_with_index { |value, index| assert (regression_decoded[index] - value).abs <= 1e-6 }
    assert_equal [0.0, 0.0], RegressionTransformer.fit_linear([])
    assert_equal [5.0, 0.0], RegressionTransformer.fit_linear([5.0])
    empty_reg = decode(->(in_stream) { RegressionTransformer.read_from(in_stream) },
                       encode(->(out) { RegressionTransformer.write_to(out, []) }))
    assert_equal [], empty_reg
    assert_invalid { PolynomialEquationQuantizer.write_to(ByteArrayBitOutputStream.new, linear, -1) }
    assert_invalid { PolynomialEquationQuantizer.write_to(ByteArrayBitOutputStream.new, linear, 9) }
    assert_invalid { PolynomialEquationQuantizer.write_to(ByteArrayBitOutputStream.new, nil, 1) }
    bad_poly = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { PolynomialEquationQuantizer.read_from(ByteArrayBitInputStream.new(bad_poly)) }
    assert_invalid { RegressionTransformer.fit_linear(nil) }
    bad_reg = encode(->(out) {
      BitStreamCodecSupport.write_int(out, -1)
      BitStreamCodecSupport.write_double(out, 0.0)
      BitStreamCodecSupport.write_double(out, 0.0)
    })
    assert_invalid { RegressionTransformer.read_from(ByteArrayBitInputStream.new(bad_reg)) }
  end

  def test_lossy_group_wise_quantizer_and_orthogonal_codec
    values = [1.0, -2.0, 0.5, 9.5, 3.0, -0.25, 0.0, 21.0, -0.5]
    formats = [GroupWiseQuantizer::Format::INT4, GroupWiseQuantizer::Format::INT3, GroupWiseQuantizer::Format::NF4]
    formats.each do |format_value|
      quantized = GroupWiseQuantizer.quantize(values, 4, format_value, 1)
      assert_equal values.length, quantized.value_count
      assert_equal 4, quantized.group_size
      assert_equal format_value, quantized.format
      assert_equal 1, quantized.outlier_limit
      assert_equal 3, quantized.group_count
      assert_equal [1, 1, 1], quantized.outlier_counts
      assert_equal 3, quantized.outlier_indices[0]
      assert_equal 9.5, quantized.outlier_values[0]
      assert_equal 7, quantized.outlier_indices[4]
      assert_equal 21.0, quantized.outlier_values[4]
      assert_equal 8, quantized.outlier_indices[8]
      assert_equal(-0.5, quantized.outlier_values[8])
      restored = GroupWiseQuantizer.dequantize(quantized)
      assert_equal values.length, restored.length
      quantized.group_count.times do |group|
        start = group * 4
        end_index = [values.length, start + 4].min
        scale = quantized.scales[group]
        quantized.outlier_counts[group].times do |entry|
          assert_equal quantized.outlier_values[start + entry], restored[quantized.outlier_indices[start + entry]]
        end
        (start...end_index).each do |index|
          is_outlier = quantized.outlier_counts[group].times.any? do |entry|
            quantized.outlier_indices[start + entry] == index
          end
          next if is_outlier

          if format_value == GroupWiseQuantizer::Format::NF4
            maximum = values[start...end_index].map(&:abs).max
            assert (values[index] - restored[index]).abs <= maximum * 0.35 + 1e-5
          else
            assert (values[index] - restored[index]).abs <= scale * 0.5 + 1e-5
          end
        end
      end
    end
    empty = GroupWiseQuantizer.quantize([], 4, GroupWiseQuantizer::Format::INT4, 1)
    assert_equal 0, empty.group_count
    assert_equal [], GroupWiseQuantizer.dequantize(empty)
    zeros = GroupWiseQuantizer.quantize([0.0, 0.0, 0.0], 2, GroupWiseQuantizer::Format::INT4, 1)
    assert_equal [0.0, 0.0, 0.0], GroupWiseQuantizer.dequantize(zeros)
    all_outliers = GroupWiseQuantizer.quantize([1.0, -5.0], 2, GroupWiseQuantizer::Format::INT4, 5)
    assert_equal [2], all_outliers.outlier_counts
    assert_equal [1.0, -5.0], GroupWiseQuantizer.dequantize(all_outliers)
    single = GroupWiseQuantizer.quantize([3.25], 4, GroupWiseQuantizer::Format::INT4, 0)
    assert_equal 1, single.group_count
    assert_equal 1, GroupWiseQuantizer.dequantize(single).length
    signed_codes = GroupWiseQuantizer.quantize([-7.0, 7.0], 2, GroupWiseQuantizer::Format::INT4, 0)
    assert signed_codes.codes.all? { |code| code >= -7 && code <= 7 }
    defensive = GroupWiseQuantizer.quantize([1.0, 9.0], 2, GroupWiseQuantizer::Format::INT4, 1)
    original_scale = defensive.scales[0]
    assert_raises(FrozenError) { defensive.scales[0] = 99.0 }
    assert_equal original_scale, defensive.scales[0]
    assert_invalid { GroupWiseQuantizer.quantize(nil, 2, GroupWiseQuantizer::Format::INT4, 0) }
    assert_invalid { GroupWiseQuantizer.quantize([1.0], 0, GroupWiseQuantizer::Format::INT4, 0) }
    assert_invalid { GroupWiseQuantizer.quantize([1.0], 2, nil, 0) }
    assert_invalid { GroupWiseQuantizer.quantize([1.0], 2, GroupWiseQuantizer::Format::INT4, -1) }
    assert_invalid { GroupWiseQuantizer.dequantize(nil) }

    values = Array.new(100) { |index| Math.sin(index * 0.21) * 7.0 + Math.cos(index * 0.07) * 2.0 }
    epsilon = 0.05
    [1, 4, 8, 16, 32].each do |block_size|
      hint = OrthogonalBlockFloatCodec::Hint.new(block_size, epsilon)
      result = OrthogonalBlockFloatCodec.compress(values, hint)
      assert_equal values.length, result.value_count
      assert_equal block_size, result.block_size
      assert_equal epsilon, result.max_absolute_error
      assert_equal (values.length + block_size - 1) / block_size, result.block_count
      assert_equal hint.step_size, result.step_size
      restored = OrthogonalBlockFloatCodec.decompress(result)
      assert_equal values.length, restored.length
      max_error = values.each_with_index.map { |value, index| (value - restored[index]).abs }.max
      assert max_error <= epsilon + 1e-4
    end
    hint = OrthogonalBlockFloatCodec::Hint.new(8, 0.1)
    assert_equal [], OrthogonalBlockFloatCodec.decompress(OrthogonalBlockFloatCodec.compress([], hint))
    padded = OrthogonalBlockFloatCodec.compress([1.0, 2.0, 3.0], OrthogonalBlockFloatCodec::Hint.new(4, 0.1))
    assert_equal 1, padded.block_count
    assert_equal 3, OrthogonalBlockFloatCodec.decompress(padded).length
    assert_raises(FrozenError) { padded.coefficients[0] = 123_456 }
    assert_in_delta 0.1, OrthogonalBlockFloatCodec::Hint.new(4, 0.1).step_size, 1e-12
    assert_invalid { OrthogonalBlockFloatCodec::Hint.new(0, 0.1) }
    assert_invalid { OrthogonalBlockFloatCodec::Hint.new(4, 0.0) }
    assert_invalid { OrthogonalBlockFloatCodec::Hint.new(4, Float::NAN) }
    assert_invalid { OrthogonalBlockFloatCodec::Hint.new(4, Float::INFINITY) }
    assert_invalid { OrthogonalBlockFloatCodec.compress([Float::NAN], hint) }
    assert_invalid { OrthogonalBlockFloatCodec.compress(nil, hint) }
    assert_invalid { OrthogonalBlockFloatCodec.compress([1.0], nil) }
    assert_invalid { OrthogonalBlockFloatCodec.decompress(nil) }
  end

  def test_lossy_tensor_train_packing_and_kv_cache
    first = TensorTrainPacking::Core.new(1, 2, 2, [1.0, 2.0, 3.0, 4.0])
    second = TensorTrainPacking::Core.new(2, 2, 1, [5.0, 6.0, 7.0, 8.0])
    cores = [first, second]
    assert_equal 1, first.left_rank
    assert_equal 2, first.physical_size
    assert_equal 2, first.right_rank
    assert_equal 4.0, first.value(0, 1, 1)
    assert_equal [19.0, 22.0, 43.0, 50.0], TensorTrainPacking.contract(cores)
    assert_equal 19.0, TensorTrainPacking.contract_at(cores, [0, 0])
    assert_equal 22.0, TensorTrainPacking.contract_at(cores, [0, 1])
    assert_equal 43.0, TensorTrainPacking.contract_at(cores, [1, 0])
    assert_equal 50.0, TensorTrainPacking.contract_at(cores, [1, 1])
    encoded = encode(->(out) { TensorTrainPacking.pack(out, cores) })
    restored = TensorTrainPacking.unpack(ByteArrayBitInputStream.new(encoded))
    assert_equal 2, restored.length
    assert_equal [19.0, 22.0, 43.0, 50.0], TensorTrainPacking.contract(restored)
    assert_equal [], TensorTrainPacking.contract([])
    assert_raises(FrozenError) { first.values[0] = 9.0 }
    middle = TensorTrainPacking::Core.new(2, 2, 2, [1.0, 0.0, 2.0, 0.0, 0.0, 3.0, 0.0, 4.0])
    last = TensorTrainPacking::Core.new(2, 2, 1, [1.0, 2.0, 3.0, 4.0])
    three_cores = [first, middle, last]
    dense = TensorTrainPacking.contract(three_cores)
    assert_equal [19.0, 26.0, 26.0, 36.0, 39.0, 54.0, 54.0, 76.0], dense
    2.times do |x|
      2.times do |y|
        2.times do |z|
          assert_equal dense[x * 4 + y * 2 + z], TensorTrainPacking.contract_at(three_cores, [x, y, z])
        end
      end
    end
    assert_invalid { TensorTrainPacking::Core.new(0, 2, 1, []) }
    assert_invalid { TensorTrainPacking::Core.new(1, 2, 1, [1.0]) }
    assert_raises(IndexOutOfBoundsError) { first.value(-1, 0, 0) }
    assert_raises(IndexOutOfBoundsError) { first.value(0, 2, 0) }
    assert_raises(IndexOutOfBoundsError) { first.value(0, 0, 2) }
    assert_raises(IndexOutOfBoundsError) { TensorTrainPacking.contract_at(three_cores, [-1, 0, 0]) }
    assert_invalid { TensorTrainPacking.contract_at(three_cores, [0, 0]) }
    assert_invalid { TensorTrainPacking.contract_at(nil, [0, 0]) }
    assert_invalid { TensorTrainPacking.contract_at(three_cores, nil) }
    assert_invalid { TensorTrainPacking.contract(nil) }
    assert_invalid { TensorTrainPacking.pack(nil, cores) }
    assert_invalid { TensorTrainPacking.pack(ByteArrayBitOutputStream.new, nil) }
    assert_invalid { TensorTrainPacking.pack(ByteArrayBitOutputStream.new, [nil]) }
    assert_invalid { TensorTrainPacking.unpack(nil) }
    assert_invalid { TensorTrainPacking.contract([first]) }
    assert_invalid { TensorTrainPacking.contract([TensorTrainPacking::Core.new(2, 2, 1, [1.0, 2.0, 3.0, 4.0])]) }
    assert_invalid do
      TensorTrainPacking.contract([
        TensorTrainPacking::Core.new(1, 2, 2, [1.0, 2.0, 3.0, 4.0]),
        TensorTrainPacking::Core.new(1, 2, 1, [1.0, 2.0])
      ])
    end
    negative_count = encode(->(out) { BitStreamCodecSupport.write_int(out, -1) })
    assert_invalid { TensorTrainPacking.unpack(ByteArrayBitInputStream.new(negative_count)) }
    invalid_dims = encode(->(out) {
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 0)
      BitStreamCodecSupport.write_int(out, 1)
      BitStreamCodecSupport.write_int(out, 1)
    })
    assert_invalid { TensorTrainPacking.unpack(ByteArrayBitInputStream.new(invalid_dims)) }

    values = [1.0, 2.0, 1.1, 2.1, 50.0, 2.2, 1.2, 2.3]
    hint = KvCacheDeltaCodec::Hint.new(2, 1)
    result = KvCacheDeltaCodec.encode(values, hint)
    assert_equal 4, result.sequence_length
    assert_equal 2, result.channels
    assert_equal 1, result.outlier_limit
    restored = KvCacheDeltaCodec.decode(result)
    assert_equal 50.0, restored[4]
    assert_equal 1.0, restored[0]
    assert (restored[2] - 1.1).abs <= 0.5
    assert (restored[7] - 2.3).abs <= 0.5
    assert_equal 4, result.outlier_indices.length
    assert_equal 1, result.outlier_counts[2]
    assert_equal 4, result.outlier_indices[2]
    assert_equal 50.0, result.outlier_values[2]
    empty = KvCacheDeltaCodec.encode([], KvCacheDeltaCodec::Hint.new(2, 1))
    assert_equal 0, empty.sequence_length
    assert_equal [], KvCacheDeltaCodec.decode(empty)
    assert_equal 0, empty.codes.length
    assert_equal 0, empty.outlier_indices.length
    assert_in_delta 1.0 / 7.0, KvCacheDeltaCodec.encode([1.0], KvCacheDeltaCodec::Hint.new(1, 0)).channel_scales[0], 1e-7
    assert_raises(FrozenError) { result.channel_scales[0] = 99.0 }
    assert_invalid { KvCacheDeltaCodec.encode(nil, hint) }
    assert_invalid { KvCacheDeltaCodec.encode(values, nil) }
    assert_invalid { KvCacheDeltaCodec.encode([0.0, 0.0, 0.0], hint) }
    assert_invalid { KvCacheDeltaCodec::Hint.new(0, 0) }
    assert_invalid { KvCacheDeltaCodec::Hint.new(2, -1) }
    assert_invalid { KvCacheDeltaCodec.decode(nil) }
  end

  def test_lossy_sketches_matryoshka_and_top_k
    vector = Array.new(128) { |index| Math.sin(index * 0.37) + (index % 5) * 0.1 }
    first = JohnsonLindenstraussSketch.sketch(vector, 64, 2, 12_345)
    second = JohnsonLindenstraussSketch.sketch(vector, 64, 2, 12_345)
    different = JohnsonLindenstraussSketch.sketch(vector, 64, 2, 54_321)
    assert_equal first, second
    refute_equal first, different
    assert_equal 64, first.length
    original_norm = Math.sqrt(vector.sum { |value| value * value })
    sketch_norm = Math.sqrt(first.sum { |value| value * value })
    ratio = sketch_norm / original_norm
    assert ratio > 0.5 && ratio < 2.0
    assert_equal 32, JohnsonLindenstraussSketch.sketch(vector, 32).length
    assert_equal 32, JohnsonLindenstraussSketch.sketch_with_nonzeros(vector, 32, 3).length
    assert_equal JohnsonLindenstraussSketch.sketch(vector, 16, 2, 7),
                 JohnsonLindenstraussSketch.sketch_with_seed(vector, 16, 2, 7)
    assert_equal [0.0] * 8, JohnsonLindenstraussSketch.sketch([0.0, -0.0], 8)
    floats = vector.map(&:to_f)
    float_sketch = JohnsonLindenstraussSketch.sketch_f32_with_seed(floats, 16, 3, 7)
    assert_equal 16, float_sketch.length
    assert_equal float_sketch, JohnsonLindenstraussSketch.sketch_f32_with_seed(floats, 16, 3, 7)
    assert_equal 8, JohnsonLindenstraussSketch.sketch_f32(floats, 8).length
    assert_equal JohnsonLindenstraussSketch.sketch_f32(floats, 8, 2),
                 JohnsonLindenstraussSketch.sketch_f32_with_nonzeros(floats, 8, 2)
    assert_invalid { JohnsonLindenstraussSketch.sketch(nil, 8) }
    assert_invalid { JohnsonLindenstraussSketch.sketch(vector, 0) }
    assert_invalid { JohnsonLindenstraussSketch.sketch_with_nonzeros(vector, 8, 0) }
    assert_invalid { JohnsonLindenstraussSketch.sketch_f32(nil, 8) }
    assert_invalid { JohnsonLindenstraussSketch.sketch_f32(floats, 0) }
    assert_invalid { JohnsonLindenstraussSketch.sketch_f32_with_nonzeros(floats, 8, 0) }

    matryoshka_vector = Array.new(256) { |index| Math.sin(index * 0.11) * 10.0 }
    dimensions = [64, 128, 256]
    all_layers = MatryoshkaVectorQuantizer.quantize(matryoshka_vector, dimensions, ProgressiveHintStub.new(-1))
    assert_equal 3, all_layers.length
    assert_equal 64, all_layers[0].length
    assert_equal 128, all_layers[1].length
    assert_equal 256, all_layers[2].length
    first_two = MatryoshkaVectorQuantizer.quantize(matryoshka_vector, dimensions, ProgressiveHintStub.new(1))
    assert_equal 2, first_two.length
    assert_equal 128, first_two[1].length
    first_only = MatryoshkaVectorQuantizer.quantize(matryoshka_vector, dimensions, ProgressiveHintStub.new(0))
    assert_equal 1, first_only.length
    assert_equal 64, first_only[0].length
    integer_hint = MatryoshkaVectorQuantizer.quantize(matryoshka_vector, dimensions, 1)
    assert_equal 2, integer_hint.length
    assert_invalid { MatryoshkaVectorQuantizer.quantize(nil, dimensions, ProgressiveHintStub.new(-1)) }
    assert_invalid { MatryoshkaVectorQuantizer.quantize(matryoshka_vector, nil, ProgressiveHintStub.new(-1)) }
    assert_invalid { MatryoshkaVectorQuantizer.quantize(matryoshka_vector, [], ProgressiveHintStub.new(-1)) }
    assert_invalid { MatryoshkaVectorQuantizer.quantize(matryoshka_vector, [64, 64], ProgressiveHintStub.new(-1)) }
    assert_invalid { MatryoshkaVectorQuantizer.quantize(matryoshka_vector, [300], ProgressiveHintStub.new(-1)) }
    assert_invalid { MatryoshkaVectorQuantizer.quantize(matryoshka_vector, [0], ProgressiveHintStub.new(-1)) }
    assert_invalid { MatryoshkaVectorQuantizer.quantize(matryoshka_vector, dimensions, nil) }

    gradient = [0.1, -7.0, 0.2, 3.0, -0.05]
    result = TopKSparseDeltaCodec.encode(gradient, 2)
    assert_equal gradient.length, result.length
    assert_equal 2, result.indices.length
    assert_equal 2, result.values.length
    assert_equal [1, 3], result.indices
    dense = TopKSparseDeltaCodec.decode(result)
    assert_equal(-7.0, dense[1])
    assert_equal 3.0, dense[3]
    gradient.each_with_index do |value, index|
      assert (value - (dense[index] + result.residual[index])).abs <= 1e-6
    end
    zeros = TopKSparseDeltaCodec.encode([0.0, 0.0, 0.0], 2)
    assert_equal 0.0, TopKSparseDeltaCodec.decode(zeros)[0]
    assert_equal 0.0, TopKSparseDeltaCodec.encode([0.0, 0.0, 0.0], 0).residual[0]
    assert_equal [1, 3, 2, 0, 4], TopKSparseDeltaCodec.encode(gradient, gradient.length).indices
    assert_raises(FrozenError) { result.residual[0] = 1.0 }
    assert_invalid { TopKSparseDeltaCodec.encode(nil, 1) }
    assert_invalid { TopKSparseDeltaCodec.encode(gradient, -1) }
    assert_invalid { TopKSparseDeltaCodec.encode(gradient, gradient.length + 1) }
    assert_invalid { TopKSparseDeltaCodec.decode(nil) }
  end
end
