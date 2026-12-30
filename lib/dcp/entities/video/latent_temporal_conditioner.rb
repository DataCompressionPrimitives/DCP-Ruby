# frozen_string_literal: true

module DCP
  # Deterministic integer temporal latent conditioning at 1/8 frame rate and blended intra/inter
  # refresh block selection.
  module LatentTemporalConditioner
    TEMPORAL_SCALE = 8
    SHORT_MIN = -32_768
    SHORT_MAX = 32_767

    module_function

    # Downsamples 8-frame groups to 1/8-rate latents using integer arithmetic.
    def downsample8(frames, frame_length)
      if frames.nil? || frame_length <= 0
        raise InvalidArgumentError, "Frames and frame length must be valid."
      end
      unless (frames.length % (frame_length * TEMPORAL_SCALE)).zero?
        raise InvalidArgumentError, "Frame count must be a multiple of eight."
      end

      output_frames = frames.length / (frame_length * TEMPORAL_SCALE)
      latent = Array.new(output_frames * frame_length, 0)
      output_frames.times do |frame|
        frame_length.times do |pixel|
          sum = 0
          TEMPORAL_SCALE.times do |sample|
            sum += frames[((frame * TEMPORAL_SCALE) + sample) * frame_length + pixel]
          end
          latent[(frame * frame_length) + pixel] = java_round(sum.to_f / TEMPORAL_SCALE)
        end
      end
      latent
    end

    # Repeats each latent frame eight times for deterministic 1/8-scale expansion.
    def upsample8(latent, output_frame_count, frame_length)
      if latent.nil? || output_frame_count < 0 || frame_length <= 0 ||
         (latent.length % frame_length) != 0
        raise InvalidArgumentError, "Invalid latent expansion arguments."
      end

      latent_frames = latent.length / frame_length
      if latent_frames == 0 && output_frame_count > 0
        raise InvalidArgumentError, "Empty latent cannot expand to frames."
      end

      frames = Array.new(output_frame_count * frame_length, 0)
      output_frame_count.times do |frame|
        latent_frame = [latent_frames - 1, frame / TEMPORAL_SCALE].min
        frame_length.times do |pixel|
          value = latent[(latent_frame * frame_length) + pixel]
          frames[(frame * frame_length) + pixel] = [[SHORT_MIN, value].max, SHORT_MAX].min
        end
      end
      frames
    end

    # Selects intra samples for refreshed blocks and inter samples otherwise.
    def blend_refresh(inter, intra, block_size, refreshed_blocks)
      if inter.nil? || intra.nil? || refreshed_blocks.nil?
        raise InvalidArgumentError, "Refresh inputs must not be null."
      end
      if inter.length != intra.length ||
         block_size <= 0 ||
         (inter.length % block_size) != 0 ||
         refreshed_blocks.length != inter.length / block_size
        raise InvalidArgumentError, "Invalid refresh block dimensions."
      end

      result = Array.new(inter.length)
      refreshed_blocks.each_with_index do |refreshed, block|
        start = block * block_size
        source = refreshed ? intra : inter
        block_size.times do |offset|
          result[start + offset] = source[start + offset]
        end
      end
      result
    end

    def java_round(value)
      (value + 0.5).floor
    end
    private_class_method :java_round
  end
end
