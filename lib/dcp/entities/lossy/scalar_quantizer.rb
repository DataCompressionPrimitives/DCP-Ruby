# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module ScalarQuantizer
    module_function

    def quantize(value, step_size)
      if value.is_a?(Array)
        quantize_values(value, step_size)
      elsif value.is_a?(Numeric)
        quantize_scalar(value, step_size)
      else
        raise InvalidArgumentError, "Values must not be null."
      end
    end

    def quantize_scalar(value, step_size)
      validate_step(step_size)
      unless value.is_a?(Numeric) && value.to_f.finite?
        raise InvalidArgumentError, "Value must be finite: #{value}"
      end

      quantized = LossyNumericSupport.java_round_double(value.to_f / step_size.to_f)
      if quantized < -(1 << 31) || quantized > (1 << 31) - 1
        raise InvalidArgumentError, "Quantized value out of range: #{quantized}"
      end

      quantized
    end

    def quantize_values(values, step_size)
      raise InvalidArgumentError, "Values must not be null." if values.nil?

      validate_step(step_size)
      values.map { |value| quantize_scalar(value, step_size) }
    end

    def dequantize(quantized, step_size)
      if quantized.nil?
        raise InvalidArgumentError, "Quantized values must not be null."
      elsif quantized.is_a?(String)
        dequantize_bytes(quantized, step_size)
      elsif quantized.is_a?(Array)
        dequantize_values(quantized, step_size)
      elsif quantized.is_a?(Numeric)
        dequantize_scalar(quantized, step_size)
      else
        raise InvalidArgumentError, "Quantized values must not be null."
      end
    end

    def dequantize_scalar(quantized, step_size)
      validate_step(step_size)
      quantized * step_size.to_f
    end

    def dequantize_values(quantized, step_size)
      raise InvalidArgumentError, "Quantized values must not be null." if quantized.nil?

      validate_step(step_size)
      quantized.map { |value| value * step_size.to_f }
    end

    def dequantize_bytes(quantized, step_size)
      raise InvalidArgumentError, "Quantized values must not be null." if quantized.nil?

      validate_step(step_size)
      quantized.each_byte.map do |byte|
        (byte >= 128 ? byte - 256 : byte) * step_size.to_f
      end
    end

    def validate_step(step_size)
      unless step_size.is_a?(Numeric) && step_size.to_f.positive? && step_size.to_f.finite?
        raise InvalidArgumentError, "Step size must be positive and finite."
      end
    end
    private_class_method :validate_step

    def write_to(out, values, step_size)
      quantized = quantize_values(values, step_size)
      BitStreamCodecSupport.write_int(out, quantized.length)
      BitStreamCodecSupport.write_double(out, step_size)
      quantized.each { |value| BitStreamCodecSupport.write_int(out, value) }
      nil
    end

    def read_from(in_stream)
      count = BitStreamCodecSupport.read_int(in_stream)
      step_size = BitStreamCodecSupport.read_double(in_stream)
      if count < 0 || !(step_size > 0.0)
        raise InvalidArgumentError, "Invalid scalar quantizer header."
      end

      Array.new(count) do
        BitStreamCodecSupport.read_int(in_stream) * step_size
      end
    end
  end
end
