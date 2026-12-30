# frozen_string_literal: true

require_relative "../../errors"
require_relative "support"

module DCP
  module IntraPredictor
    DC = 0
    PLANAR = 1
    VERTICAL = 2
    HORIZONTAL = 3
    MODE_COUNT = 4

    module_function

    def predict(frame, width, height, x, y, block_size, mode, fallback)
      if frame.nil? || width <= 0 || height <= 0 || frame.length != width * height
        raise InvalidArgumentError, "Invalid intra prediction frame."
      end
      if block_size < 1 || x < 0 || y < 0 || x + block_size > width || y + block_size > height
        raise InvalidArgumentError, "Invalid intra prediction block bounds."
      end
      if mode < 0 || mode >= MODE_COUNT
        raise InvalidArgumentError, "Unknown intra prediction mode: #{mode}"
      end

      prediction = Array.new(block_size * block_size, 0)
      top = Array.new(block_size, 0)
      left = Array.new(block_size, 0)
      has_top = false
      has_left = false
      sum = 0
      count = 0
      if y > 0
        has_top = true
        block_size.times do |index|
          top[index] = frame[(y - 1) * width + x + index]
          sum += top[index]
          count += 1
        end
      end
      if x > 0
        has_left = true
        block_size.times do |index|
          left[index] = frame[(y + index) * width + x - 1]
          sum += left[index]
          count += 1
        end
      end
      dc = count.zero? ? fallback : SpecializedSupport.trunc_div(sum + (count / 2), count)

      block_size.times do |row|
        block_size.times do |column|
          value =
            case mode
            when DC
              dc
            when PLANAR
              if has_top && has_left
                SpecializedSupport.trunc_div(top[column] + left[row], 2)
              elsif has_top
                top[column]
              elsif has_left
                left[row]
              else
                fallback
              end
            when VERTICAL
              has_top ? top[column] : fallback
            when HORIZONTAL
              has_left ? left[row] : fallback
            else
              raise InvalidArgumentError, "Unknown intra prediction mode: #{mode}"
            end
          prediction[row * block_size + column] = [[0, value].max, 255].min
        end
      end
      prediction
    end
  end
end
