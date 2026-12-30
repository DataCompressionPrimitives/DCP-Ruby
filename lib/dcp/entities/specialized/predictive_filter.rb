# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"

module DCP
  module PredictiveFilter
    NONE = 0
    SUB = 1
    UP = 2
    AVERAGE = 3
    PAETH = 4

    module_function

    def predict(filter, left, up, up_left)
      case filter
      when NONE
        0
      when SUB
        left
      when UP
        up
      when AVERAGE
        ((left + up) & Constants::MASK_32) >> 1
      when PAETH
        paeth(left, up, up_left)
      else
        raise InvalidArgumentError, "Unknown predictive filter: #{filter}"
      end
    end

    def encode(filter, value, left, up, up_left)
      (value - predict(filter, left, up, up_left)) & 0xFF
    end

    def decode(filter, value, left, up, up_left)
      (value + predict(filter, left, up, up_left)) & 0xFF
    end

    def paeth(left, up, up_left)
      estimate = left + up - up_left
      left_distance = (estimate - left).abs
      up_distance = (estimate - up).abs
      up_left_distance = (estimate - up_left).abs
      return left if left_distance <= up_distance && left_distance <= up_left_distance
      return up if up_distance <= up_left_distance

      up_left
    end
  end
end
