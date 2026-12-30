# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../examples/support"
require_relative "../../examples/video_support"
require_relative "../../examples/vvc_frame_codec"
require_relative "../../examples/vvc_frame_example"
require_relative "../../examples/mp4_bp_frame_example"
require_relative "../../examples/next_gen_video_example"

class VideoExamplesTest < Minitest::Test
  include DCP
  include DCP::Examples

  def test_vvc_intra_frame_round_trip_psnr_and_validation
    width = 64
    height = 48
    pixels = VideoSupport.sample_grayscale(width, height)
    encoded = VvcFrameCodec.encode(width, height, pixels, 6.0)
    decoded = VvcFrameCodec.decode(encoded)

    assert_equal pixels.length, decoded.length
    quality = VvcFrameExample.psnr(pixels, decoded)
    assert_operator quality, :>, 25.0
    assert_operator encoded.bytesize, :<, pixels.length
    assert decoded.all? { |value| value.between?(0, 255) }

    summary = VvcFrameExample.run
    assert_equal width, summary.width
    assert_equal height, summary.height
    assert_equal pixels.length, summary.raw_bytes
    assert_operator summary.encoded_bytes, :<, summary.raw_bytes
    assert_operator summary.psnr, :>, 25.0

    assert_invalid { VvcFrameCodec.encode(width, height, pixels, 0.0) }
    assert_invalid { VvcFrameCodec.encode(width, height, pixels, -1.0) }
    assert_invalid { VvcFrameCodec.encode(width, height, pixels, Float::NAN) }
    assert_invalid { VvcFrameCodec.encode(width, height, pixels, Float::INFINITY) }
    assert_invalid { VvcFrameCodec.encode(0, height, pixels, 6.0) }
    assert_invalid { VvcFrameCodec.encode(width, height, pixels[0...-1], 6.0) }
    assert_invalid { VvcFrameCodec.decode("bad".b) }
    assert_invalid { VvcFrameCodec.decode(encoded.byteslice(0, encoded.bytesize - 1)) }
    assert_invalid { VvcFrameCodec.decode("\x00".b + encoded.byteslice(1..)) }
  end

  def test_mp4_bp_gop_round_trip_panning_crop_and_validation
    frames = Array.new(8) { |frame| Mp4BpFrameExample.sample_frame(frame) }
    encoded = Mp4BpFrameExample.encode(frames)
    decoded = Mp4BpFrameExample.decode(encoded)

    assert_equal frames.length, decoded.length
    frames.each_index do |index|
      assert_equal frames[index], decoded[index], "frame #{index}"
    end
    assert_operator encoded.bytesize, :<, frames.length * 1024 / 2

    summary = Mp4BpFrameExample.run
    assert_equal 8, summary.frame_count
    assert_equal 8 * 1024, summary.raw_bytes
    assert_equal encoded.bytesize, summary.encoded_bytes
    assert summary.exact

    mp4_fixture = Support.read_fixture("public/videolan/90rotation.mp4")
    source = mp4_fixture.byteslice(0, 256 * 240).bytes
    pan_frames = Array.new(8) do |frame|
      crop = VideoSupport.sample_crop(
        source, 256, 240, 32, 32, frame * 3, frame * 2
      )
      crop.pack("C*")
    end
    pan_encoded = Mp4BpFrameExample.encode(pan_frames)
    pan_decoded = Mp4BpFrameExample.decode(pan_encoded)
    pan_frames.each_index do |index|
      assert_equal pan_frames[index], pan_decoded[index], "pan frame #{index}"
    end
    assert_operator pan_encoded.bytesize, :<, 8192

    edge_crop = VideoSupport.sample_crop(source, 256, 240, 32, 32, -5, 230)
    assert_equal 32 * 32, edge_crop.length

    assert_invalid { Mp4BpFrameExample.encode(frames[0, 3]) }
    assert_invalid { Mp4BpFrameExample.encode([frames[0][0...-1], frames[1], frames[2], frames[3]]) }
    assert_invalid { Mp4BpFrameExample.decode("bad".b) }
    assert_invalid { Mp4BpFrameExample.decode(encoded.byteslice(0, encoded.bytesize - 1)) }
    assert_invalid { Mp4BpFrameExample.decode(encoded.byteslice(0..-5)) }
  end

  def test_next_gen_video_pipeline_combines_components
    result = NextGenVideoExample.run

    assert_equal 8, result.frame_count
    assert result.mp4_exact
    assert_operator result.mp4_bytes, :>, 0
    assert_equal 32 * 32, result.latent_values
    assert_operator result.latent_max_error, :>=, 0
    assert_equal 32 * 32, result.grain_samples
    assert_operator result.vvc_psnr, :>, 18.0
    assert_equal Mp4BpFrameExample.run.encoded_bytes, result.mp4_bytes
  end

  def test_public_video_fixtures_round_trip_with_core_codecs
    fixtures = {
      "public/videolan/90rotation.mp4" => "mp4",
      "public/videolan/bbb_360p.vvc" => "vvc"
    }
    fixtures.each do |relative, kind|
      payload = Support.read_fixture(relative)
      assert_operator payload.bytesize, :>, 1000
      [RangeCodec.new, LzCodec.new].each do |codec|
        encoded = VideoSupport.encode_stream(codec, payload)
        decoded = VideoSupport.decode_stream(codec, encoded, payload.bytesize)
        assert_equal payload, decoded, "#{relative} #{codec.class}"
      end
      if kind == "mp4"
        assert_equal "ftyp".b, payload.byteslice(4, 4)
      else
        assert_includes payload, "\x00\x00\x00\x01".b
      end
    end
  end

  def test_fixture_bytes_encode_through_video_codecs
    vvc_bytes = Support.read_fixture("public/videolan/bbb_360p.vvc")
    pixels = vvc_bytes.byteslice(0, 64 * 48).bytes
    encoded = VvcFrameCodec.encode(64, 48, pixels, 8.0)
    decoded = VvcFrameCodec.decode(encoded)
    assert_equal pixels.length, decoded.length
    quality = VvcFrameExample.psnr(pixels, decoded)
    assert_operator quality, :>, 10.0
  end

  private

  def assert_invalid(&block)
    assert_raises(InvalidArgumentError, &block)
  end
end
