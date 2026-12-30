# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module ExponentialRangeTransformer
    module_function

    def write_to(out, values, bits)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Bits must be 1-32: #{bits}" if bits < 1 || bits > 32

      minimum_log = Float::INFINITY
      maximum_log = -Float::INFINITY
      values.each do |value|
        float_value = value.to_f
        unless value.is_a?(Numeric) && float_value.finite? && float_value.positive?
          raise InvalidArgumentError, "Exponential range values must be positive finite: #{value}"
        end

        logarithm = Math.log(float_value)
        minimum_log = logarithm if logarithm < minimum_log
        maximum_log = logarithm if logarithm > maximum_log
      end
      if values.empty?
        minimum_log = 0.0
        maximum_log = 0.0
      end
      levels = (1 << bits) - 1
      log_range = maximum_log - minimum_log
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_int(out, bits)
      BitStreamCodecSupport.write_double(out, minimum_log)
      BitStreamCodecSupport.write_double(out, maximum_log)
      values.each do |value|
        quantized =
          if log_range.zero?
            0
          else
            LossyNumericSupport.java_round_double(
              ((Math.log(value.to_f) - minimum_log) / log_range) * levels
            )
          end
        BitStreamCodecSupport.write_unsigned(out, quantized, bits)
      end
      nil
    end

    def read_from(in_stream)
      count = BitStreamCodecSupport.read_int(in_stream)
      bits = BitStreamCodecSupport.read_int(in_stream)
      if count < 0 || bits < 1 || bits > 32
        raise InvalidArgumentError, "Invalid exponential range header."
      end

      minimum_log = BitStreamCodecSupport.read_double(in_stream)
      maximum_log = BitStreamCodecSupport.read_double(in_stream)
      levels = ((1 << bits) - 1).to_f
      Array.new(count) do
        quantized = BitStreamCodecSupport.read_unsigned(in_stream, bits)
        logarithm =
          if levels.zero?
            minimum_log
          else
            minimum_log + (quantized.to_f / levels) * (maximum_log - minimum_log)
          end
        LossyNumericSupport.java_exp(logarithm)
      end
    end
  end
end
