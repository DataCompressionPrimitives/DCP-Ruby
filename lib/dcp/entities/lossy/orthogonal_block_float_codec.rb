# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"
require_relative "scalar_quantizer"
require_relative "../signal"

module DCP
  module OrthogonalBlockFloatCodec
    class Hint
      attr_reader :block_size, :max_absolute_error

      def initialize(block_size, max_absolute_error)
        raise InvalidArgumentError, "Block size must be positive: #{block_size}" if block_size <= 0
        unless max_absolute_error.is_a?(Numeric) && max_absolute_error.to_f.positive? &&
               max_absolute_error.to_f.finite?
          raise InvalidArgumentError, "Max absolute error must be positive and finite."
        end

        @block_size = block_size
        @max_absolute_error = max_absolute_error.to_f
        freeze
      end

      def step_size
        2.0 * @max_absolute_error / Math.sqrt(@block_size)
      end
    end

    class Result
      attr_reader :value_count, :block_size, :max_absolute_error, :step_size, :coefficients

      def initialize(value_count, block_size, max_absolute_error, step_size, coefficients)
        @value_count = value_count
        @block_size = block_size
        @max_absolute_error = max_absolute_error
        @step_size = step_size
        @coefficients = coefficients.dup.freeze
        freeze
      end

      def block_count
        @coefficients.length / @block_size
      end
    end

    module_function

    def compress(values, hint)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Hint must not be null." if hint.nil?

      float_values = values.map { |value| LossyNumericSupport.to_f32(value.to_f) }
      block_size = hint.block_size
      block_count =
        if float_values.empty?
          0
        else
          (float_values.length + block_size - 1) / block_size
        end
      coefficients = Array.new(block_count * block_size, 0)
      step = hint.step_size
      block_count.times do |block|
        input_block = Array.new(block_size, 0.0)
        block_size.times do |index|
          source = block * block_size + index
          input_block[index] = source < float_values.length ? float_values[source] : 0.0
        end
        transformed = DiscreteCosineTransform.forward(input_block)
        block_size.times do |index|
          coefficients[block * block_size + index] =
            ScalarQuantizer.quantize(transformed[index], step)
        end
      end
      Result.new(float_values.length, block_size, hint.max_absolute_error, step, coefficients)
    end

    def decompress(result)
      raise InvalidArgumentError, "Result must not be null." if result.nil?

      restored = Array.new(result.value_count, 0.0)
      block_size = result.block_size
      result.block_count.times do |block|
        coefficients = Array.new(block_size) do |index|
          ScalarQuantizer.dequantize(
            result.coefficients[block * block_size + index], result.step_size
          )
        end
        spatial = DiscreteCosineTransform.inverse(coefficients)
        block_size.times do |index|
          destination = block * block_size + index
          if destination < restored.length
            restored[destination] = LossyNumericSupport.to_f32(spatial[index])
          end
        end
      end
      restored
    end
  end
end
