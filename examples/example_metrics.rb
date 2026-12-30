# frozen_string_literal: true

require "dcp"

module DCP
  module Examples
    module ExampleMetrics
      module_function

      def psnr(original, reconstructed)
        raise InvalidArgumentError, "Image arrays must not be null." if original.nil? || reconstructed.nil?
        unless original.length == reconstructed.length
          raise InvalidArgumentError, "Image sizes must match."
        end
        return Float::NAN if original.length.zero?

        error = 0.0
        original.length.times do |index|
          difference = original[index].to_f - reconstructed[index].to_f
          error += difference * difference
        end
        mean_squared_error = error / original.length
        return Float::INFINITY if mean_squared_error.zero?

        10.0 * Math.log10((255.0 * 255.0) / mean_squared_error)
      end

      def snr(original, reconstructed)
        raise InvalidArgumentError, "Audio arrays must not be null." if original.nil? || reconstructed.nil?
        unless original.length == reconstructed.length
          raise InvalidArgumentError, "Audio sizes must match."
        end

        signal = 0.0
        noise = 0.0
        original.length.times do |index|
          original_value = original[index].to_f
          difference = original_value - reconstructed[index].to_f
          signal += original_value * original_value
          noise += difference * difference
        end
        return Float::INFINITY if noise.zero?

        10.0 * Math.log10(signal / noise)
      end

      def relative_error(expected, actual)
        raise InvalidArgumentError, "Vector arrays must not be null." if expected.nil? || actual.nil?
        unless expected.length == actual.length
          raise InvalidArgumentError, "Vector sizes must match."
        end

        error_squared = 0.0
        signal_squared = 0.0
        expected.length.times do |index|
          expected_value = expected[index].to_f
          difference = expected_value - actual[index].to_f
          error_squared += difference * difference
          signal_squared += expected_value * expected_value
        end
        return 0.0 if signal_squared.zero?

        Math.sqrt(error_squared / signal_squared)
      end
    end
  end
end
