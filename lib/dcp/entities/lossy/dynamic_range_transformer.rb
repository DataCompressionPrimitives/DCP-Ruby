# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module DynamicRangeTransformer
    module_function

    def write_to(out, values, bits)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Bits must be 1-32: #{bits}" if bits < 1 || bits > 32

      minimum = Float::INFINITY
      maximum = -Float::INFINITY
      values.each do |value|
        unless value.is_a?(Numeric) && value.to_f.finite?
          raise InvalidArgumentError, "Values must be finite."
        end

        float_value = value.to_f
        minimum = LossyNumericSupport.java_min_f64(minimum, float_value)
        maximum = LossyNumericSupport.java_max_f64(maximum, float_value)
      end
      if values.empty?
        minimum = 0.0
        maximum = 0.0
      end
      levels = (1 << bits) - 1
      value_range = maximum - minimum
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_int(out, bits)
      BitStreamCodecSupport.write_double(out, minimum)
      BitStreamCodecSupport.write_double(out, maximum)
      values.each do |value|
        quantized =
          if value_range.zero?
            0
          else
            LossyNumericSupport.java_round_double(
              ((value.to_f - minimum) / value_range) * levels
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
        raise InvalidArgumentError, "Invalid dynamic range header."
      end

      minimum = BitStreamCodecSupport.read_double(in_stream)
      maximum = BitStreamCodecSupport.read_double(in_stream)
      levels = ((1 << bits) - 1).to_f
      Array.new(count) do
        quantized = BitStreamCodecSupport.read_unsigned(in_stream, bits)
        if levels.zero?
          minimum
        else
          minimum + (quantized.to_f / levels) * (maximum - minimum)
        end
      end
    end
  end
end
