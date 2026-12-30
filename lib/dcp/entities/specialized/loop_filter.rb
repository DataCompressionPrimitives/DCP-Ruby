# frozen_string_literal: true

require_relative "../../errors"
require_relative "support"

module DCP
  module LoopFilter
    module_function

    def deblock(frame, width, height, block_size, threshold)
      if frame.nil? || width <= 0 || height <= 0 || frame.length != width * height
        raise InvalidArgumentError, "Invalid loop filter frame."
      end
      raise InvalidArgumentError, "Block size must be positive." if block_size < 1
      return nil if threshold <= 0

      y = 0
      while y < height
        x = block_size
        while x < width
          smooth(frame, y * width + x - 1, y * width + x, threshold)
          x += block_size
        end
        y += 1
      end
      y = block_size
      while y < height
        x = 0
        while x < width
          smooth(frame, (y - 1) * width + x, y * width + x, threshold)
          x += 1
        end
        y += block_size
      end
      nil
    end

    def smooth(frame, first_index, second_index, threshold)
      first = frame[first_index]
      second = frame[second_index]
      return unless (first - second).abs <= threshold

      frame[first_index] = SpecializedSupport.trunc_div(3 * first + second + 2, 4)
      frame[second_index] = SpecializedSupport.trunc_div(3 * second + first + 2, 4)
    end
    private_class_method :smooth
  end
end
