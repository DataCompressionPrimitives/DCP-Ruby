# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module RegressionTransformer
    module_function

    def fit_linear(values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?

      count = values.length
      mean_x = (count - 1) / 2.0
      mean_y = 0.0
      values.each { |value| mean_y += value.to_f }
      mean_y = count.zero? ? 0.0 : mean_y / count
      covariance = 0.0
      variance_x = 0.0
      values.each_with_index do |value, index|
        dx = index - mean_x
        covariance += dx * (value.to_f - mean_y)
        variance_x += dx * dx
      end
      slope = variance_x.zero? ? 0.0 : covariance / variance_x
      intercept = mean_y - slope * mean_x
      [intercept, slope]
    end

    def write_to(out, values)
      coefficients = fit_linear(values)
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_double(out, coefficients[0])
      BitStreamCodecSupport.write_double(out, coefficients[1])
      nil
    end

    def read_from(in_stream)
      count = BitStreamCodecSupport.read_int(in_stream)
      intercept = BitStreamCodecSupport.read_double(in_stream)
      slope = BitStreamCodecSupport.read_double(in_stream)
      raise InvalidArgumentError, "Invalid regression count." if count < 0

      Array.new(count) { |index| intercept + slope * index }
    end
  end
end
