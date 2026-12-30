# frozen_string_literal: true

require "dcp"
require_relative "video_support"
require_relative "vvc_frame_codec"
require_relative "mp4_bp_frame_example"

module DCP
  module Examples
    NextGenVideoResult = Struct.new(
      :frame_count, :mp4_bytes, :mp4_exact, :latent_values, :latent_max_error,
      :grain_samples, :vvc_psnr,
      keyword_init: true
    )

    class NextGenVideoExample
      Result = NextGenVideoResult
      Summary = NextGenVideoResult
      FRAME_WIDTH = 32
      FRAME_HEIGHT = 32
      FRAME_SIZE = FRAME_WIDTH * FRAME_HEIGHT
      REFRESH_BLOCK_SIZE = 4
      GRAIN_INTENSITY = 32
      GRAIN_CORRELATION = 96
      GRAIN_SEED = 0x5EED
      VVC_QUANTIZATION_STEP = 8.0

      class << self
        def run
          frames = Array.new(8) { |frame| Mp4BpFrameExample.sample_frame(frame) }
          mp4_encoded = Mp4BpFrameExample.encode(frames)
          mp4_decoded = Mp4BpFrameExample.decode(mp4_encoded)
          exact = mp4_decoded.length == frames.length &&
                  frames.each_index.all? { |index| frames[index] == mp4_decoded[index] }

          temporal_frames = []
          frames.each do |frame|
            frame.each_byte { |byte| temporal_frames << (byte & 0xFF) }
          end
          latent = LatentTemporalConditioner.downsample8(temporal_frames, FRAME_SIZE)
          expanded = LatentTemporalConditioner.upsample8(latent, frames.length, FRAME_SIZE)
          max_error = 0
          temporal_frames.each_index do |index|
            difference = (temporal_frames[index] - expanded[index]).abs
            max_error = difference if difference > max_error
          end

          inter = frames[0].each_byte.to_a
          intra = frames[1].each_byte.to_a
          refreshed_blocks = Array.new(FRAME_SIZE / REFRESH_BLOCK_SIZE) do |block|
            (block % 3).zero?
          end
          LatentTemporalConditioner.blend_refresh(
            inter, intra, REFRESH_BLOCK_SIZE, refreshed_blocks
          )

          grain = FilmGrainSideChannel.new(
            GRAIN_INTENSITY, GRAIN_CORRELATION, GRAIN_SEED
          ).generate(FRAME_SIZE)
          pixels = frames[0].each_byte.to_a
          vvc_encoded = VvcFrameCodec.encode(
            FRAME_WIDTH, FRAME_HEIGHT, pixels, VVC_QUANTIZATION_STEP
          )
          vvc_decoded = VvcFrameCodec.decode(vvc_encoded)

          NextGenVideoResult.new(
            frame_count: frames.length,
            mp4_bytes: mp4_encoded.bytesize,
            mp4_exact: exact,
            latent_values: latent.length,
            latent_max_error: max_error,
            grain_samples: grain.length,
            vvc_psnr: VideoSupport.psnr(pixels, vvc_decoded)
          ).freeze
        end
      end
    end
  end
end
