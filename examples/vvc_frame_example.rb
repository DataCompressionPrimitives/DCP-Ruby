# frozen_string_literal: true

require "dcp"
require_relative "video_support"
require_relative "vvc_frame_codec"

module DCP
  module Examples
    VvcFrameSummary = Struct.new(
      :width, :height, :encoded_bytes, :raw_bytes, :psnr,
      keyword_init: true
    )

    class VvcFrameExample
      Summary = VvcFrameSummary
      WIDTH = 64
      HEIGHT = 48
      QUANTIZATION_STEP = 6.0

      class << self
        def run
          pixels = VideoSupport.sample_grayscale(WIDTH, HEIGHT)
          encoded = VvcFrameCodec.encode(WIDTH, HEIGHT, pixels, QUANTIZATION_STEP)
          decoded = VvcFrameCodec.decode(encoded)
          VvcFrameSummary.new(
            width: WIDTH,
            height: HEIGHT,
            encoded_bytes: encoded.bytesize,
            raw_bytes: pixels.length,
            psnr: psnr(pixels, decoded)
          ).freeze
        end

        def psnr(original, reconstructed)
          VideoSupport.psnr(original, reconstructed)
        end

        def sample_grayscale(width, height)
          VideoSupport.sample_grayscale(width, height)
        end
      end
    end
  end
end
