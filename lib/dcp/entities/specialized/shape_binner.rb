# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module ShapeBinner
    module_function

    def bin(values, minimum, maximum, bin_count)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Bin count must be >= 1: #{bin_count}" if bin_count < 1
      raise InvalidArgumentError, "Maximum must be >= minimum." if maximum < minimum

      value_range = maximum - minimum + 1
      histogram = Array.new(bin_count, 0)
      values.each do |value|
        clamped = [[minimum, value].max, maximum].min
        bin_index = ((clamped - minimum) * bin_count) / value_range
        bin_index = bin_count - 1 if bin_index >= bin_count
        histogram[bin_index] += 1
      end
      histogram
    end

    class << self
      alias bin_values bin
    end
  end
end
