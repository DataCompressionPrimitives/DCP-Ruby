# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module MotionPredictor
    LONG_MAX = (1 << 63) - 1

    module_function

    def find_best_translation(previous, current, width, height, search_radius)
      validate_frames(previous, current, width, height)
      raise InvalidArgumentError, "Search radius cannot be negative: #{search_radius}" if search_radius < 0

      best_dx = 0
      best_dy = 0
      best_sad = LONG_MAX
      dy = -search_radius
      while dy <= search_radius
        dx = -search_radius
        while dx <= search_radius
          sad = 0
          compared = 0
          height.times do |y|
            source_y = y - dy
            next if source_y < 0 || source_y >= height

            width.times do |x|
              source_x = x - dx
              next if source_x < 0 || source_x >= width

              sad += ((current.getbyte(y * width + x) & 0xFF) -
                      (previous.getbyte(source_y * width + source_x) & 0xFF)).abs
              compared += 1
            end
          end
          if compared.positive? && sad < best_sad
            best_sad = sad
            best_dx = dx
            best_dy = dy
          end
          dx += 1
        end
        dy += 1
      end
      [best_dx, best_dy]
    end

    def predict(previous, width, height, dx, dy)
      validate_frame(previous, width, height)
      prediction = Array.new(width * height, 0)
      height.times do |y|
        source_y = y - dy
        next if source_y < 0 || source_y >= height

        width.times do |x|
          source_x = x - dx
          next if source_x < 0 || source_x >= width

          prediction[y * width + x] = previous.getbyte(source_y * width + source_x)
        end
      end
      prediction.pack("C*")
    end

    def residual(previous, current, width, height, dx, dy)
      validate_frames(previous, current, width, height)
      prediction = predict(previous, width, height, dx, dy)
      Array.new(current.bytesize) do |index|
        (current.getbyte(index) - prediction.getbyte(index)) & 0xFF
      end.pack("C*")
    end

    def reconstruct(previous, residual, width, height, dx, dy)
      validate_frames(previous, residual, width, height)
      prediction = predict(previous, width, height, dx, dy)
      Array.new(residual.bytesize) do |index|
        (prediction.getbyte(index) + residual.getbyte(index)) & 0xFF
      end.pack("C*")
    end

    def validate_frame(frame, width, height)
      if frame.nil? || width <= 0 || height <= 0 || frame.bytesize != width * height
        raise InvalidArgumentError, "Invalid frame dimensions or length."
      end
    end
    private_class_method :validate_frame

    def validate_frames(first, second, width, height)
      validate_frame(first, width, height)
      validate_frame(second, width, height)
    end
    private_class_method :validate_frames
  end
end
