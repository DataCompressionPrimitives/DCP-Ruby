# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../../util"
require_relative "numeric_support"

module DCP
  module JohnsonLindenstraussSketch
    module_function

    def sketch(vector, dimensions, nonzeros_per_coordinate = 2, seed = Mix64Util::GAMMA)
      raise InvalidArgumentError, "Vector must not be null." if vector.nil?

      validate_dimensions(dimensions, nonzeros_per_coordinate)
      result = Array.new(dimensions, 0.0)
      scale = 1.0 / Math.sqrt(nonzeros_per_coordinate)
      vector.each_with_index do |coordinate_value, index|
        coordinate = coordinate_value.to_f
        value = coordinate.zero? ? 0 : LossyNumericSupport.double_raw_bits(coordinate)
        state = Mix64Util.mix(seed ^ Mix64Util.mix(((index << 32) ^ value) & Constants::MASK_64))
        nonzeros_per_coordinate.times do |nonzero|
          state = Mix64Util.mix(state + Mix64Util::GAMMA + nonzero)
          unsigned_state = BitUtil.to_unsigned_64(state)
          bucket = unsigned_state % dimensions
          sign = ((unsigned_state >> 63) & 1).zero? ? 1.0 : -1.0
          result[bucket] += coordinate * sign * scale
        end
      end
      result
    end

    def sketch_with_nonzeros(vector, dimensions, nonzeros_per_coordinate)
      sketch(vector, dimensions, nonzeros_per_coordinate)
    end

    def sketch_with_seed(vector, dimensions, nonzeros_per_coordinate, seed)
      sketch(vector, dimensions, nonzeros_per_coordinate, seed)
    end

    def sketch_f32(vector, dimensions, nonzeros_per_coordinate = 2, seed = Mix64Util::GAMMA)
      raise InvalidArgumentError, "Vector must not be null." if vector.nil?

      validate_dimensions(dimensions, nonzeros_per_coordinate)
      result = Array.new(dimensions, 0.0)
      scale = LossyNumericSupport.to_f32(1.0 / Math.sqrt(nonzeros_per_coordinate))
      vector.each_with_index do |raw_coordinate, index|
        coordinate = LossyNumericSupport.to_f32(raw_coordinate.to_f)
        value = coordinate.zero? ? 0 : LossyNumericSupport.float_raw_bits(coordinate)
        state = Mix64Util.mix(seed ^ Mix64Util.mix(((index << 32) ^ value) & Constants::MASK_64))
        nonzeros_per_coordinate.times do |nonzero|
          state = Mix64Util.mix(state + Mix64Util::GAMMA + nonzero)
          unsigned_state = BitUtil.to_unsigned_64(state)
          bucket = unsigned_state % dimensions
          sign = ((unsigned_state >> 63) & 1).zero? ? 1.0 : -1.0
          term = LossyNumericSupport.to_f32(
            LossyNumericSupport.to_f32(coordinate * sign) * scale
          )
          result[bucket] = LossyNumericSupport.to_f32(result[bucket] + term)
        end
      end
      result
    end

    def sketch_f32_with_nonzeros(vector, dimensions, nonzeros_per_coordinate)
      sketch_f32(vector, dimensions, nonzeros_per_coordinate)
    end

    def sketch_f32_with_seed(vector, dimensions, nonzeros_per_coordinate, seed)
      sketch_f32(vector, dimensions, nonzeros_per_coordinate, seed)
    end

    def validate_dimensions(dimensions, nonzeros_per_coordinate)
      if dimensions <= 0
        raise InvalidArgumentError, "Sketch dimensions must be positive: #{dimensions}"
      end
      if nonzeros_per_coordinate <= 0
        raise InvalidArgumentError,
              "Nonzeros per coordinate must be positive: #{nonzeros_per_coordinate}"
      end
    end
    private_class_method :validate_dimensions
  end
end
