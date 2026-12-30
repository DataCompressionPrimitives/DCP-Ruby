# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../bit"
require_relative "../../util/bit_util"
require_relative "../../util/zigzag_util"
require_relative "../entropy_util"
require_relative "../primitives"
require_relative "../../io"
require_relative "arithmetic_coding_engine"
require_relative "latent_entropy_model"
require_relative "latent_hyperprior"
require_relative "laplace_latent_entropy_model"

module DCP
  # Minimal VAE-style latent residual coder: prediction residuals are scalar-quantized,
  # zigzag-mapped and arithmetic coded with a pluggable latent entropy model.
  module LatentResidualCodec
    DEFAULT_ALPHABET_SIZE = 256
    WEIGHT_SCALE = 1024.0
    MAXIMUM_RESIDUAL_COUNT = (1 << 31) - 1
    MAXIMUM_WEIGHT_TOTAL = 1 << 40
    UNSPECIFIED = Object.new.freeze

    class << self
      def quantize_residuals(latents, predictions, step_size)
        validate_paired_arrays(latents, predictions, "Latents and predictions must have equal length.")
        step = validate_step_size(step_size)
        residuals = latents.each_index.map { |index| latents[index].to_f - predictions[index].to_f }
        quantize_values(residuals, step)
      end

      def reconstruct(residuals, predictions, step_size)
        validate_paired_arrays(residuals, predictions, "Residuals and predictions must have equal length.")
        step = validate_step_size(step_size)
        residuals.each_index.map do |index|
          predictions[index].to_f + residuals[index] * step
        end
      end

      def write_to(output, latents, predictions, step_size, model)
        raise InvalidArgumentError, "Output must not be null." if output.nil?
        raise InvalidArgumentError, "Model must not be null." if model.nil?

        step = validate_step_size(step_size)
        residuals = quantize_residuals(latents, predictions, step)
        Decimal.new(step).write_to(output)
        entropy_model =
          if model.is_a?(LatentHyperprior)
            model.write_to(output)
            LaplaceLatentEntropyModel.new(DEFAULT_ALPHABET_SIZE, model)
          else
            model
          end
        write_residuals(output, residuals, entropy_model)
        nil
      end

      def write_with_hyperprior(output, latents, predictions, step_size, hyperprior)
        unless hyperprior.is_a?(LatentHyperprior)
          raise InvalidArgumentError, "Hyperprior must not be null."
        end

        write_to(output, latents, predictions, step_size, hyperprior)
      end
      alias write_to_with_hyperprior write_with_hyperprior

      def write_with_model(output, latents, predictions, step_size, model)
        raise InvalidArgumentError, "Model must not be null." if model.nil?

        write_to(output, latents, predictions, step_size, model)
      end
      alias write_to_with_model write_with_model

      def read_from(input, predictions, model = UNSPECIFIED)
        raise InvalidArgumentError, "Input must not be null." if input.nil?

        if model.equal?(UNSPECIFIED)
          raise InvalidArgumentError, "Predictions must not be null." if predictions.nil?

          step_size = Decimal.read_from(input).double_value
          hyperprior = LatentHyperprior.read_from(input)
          entropy_model = LaplaceLatentEntropyModel.new(DEFAULT_ALPHABET_SIZE, hyperprior)
          read_predicted(input, predictions, step_size, entropy_model)
        else
          if predictions.nil? || model.nil?
            raise InvalidArgumentError, "Predictions and model must not be null."
          end

          step_size = Decimal.read_from(input).double_value
          read_predicted(input, predictions, step_size, model)
        end
      end

      def read_with_model(input, predictions, model)
        if predictions.nil? || model.nil?
          raise InvalidArgumentError, "Predictions and model must not be null."
        end

        read_from(input, predictions, model)
      end
      alias read_from_with_model read_with_model

      def write_residuals(output, residuals, model)
        raise InvalidArgumentError, "Output must not be null." if output.nil?
        raise InvalidArgumentError, "Residuals and model must not be null." if residuals.nil? || model.nil?
        unless residuals.respond_to?(:length) && residuals.respond_to?(:each)
          raise InvalidArgumentError, "Residuals must be a sequence."
        end

        weights = normalized_weights(model)
        total = weights.sum
        UnsignedInteger.new(residuals.length, 32).write_to(output)
        encoder = ArithmeticCodingEngine::Encoder.new(output)
        residuals.each do |residual|
          unless residual.is_a?(Integer)
            raise InvalidArgumentError, "Residual must be an integer: #{residual.inspect}"
          end

          symbol = ZigZagUtil.zigzag_encode(residual, 32)
          if symbol.negative? || symbol >= weights.length
            raise InvalidArgumentError, "Latent residual outside model alphabet: #{residual}"
          end

          cumulative = 0
          symbol.times { |index| cumulative += weights[index] }
          encoder.encode(cumulative, cumulative + weights[symbol], total)
        end
        encoder.finish
        UnsignedInteger.new(0, 32).write_to(output)
        nil
      end

      def read_residuals(input, model)
        raise InvalidArgumentError, "Input must not be null." if input.nil?
        raise InvalidArgumentError, "Model must not be null." if model.nil?

        count_long = UnsignedInteger.read_from(input, 32).value
        if count_long.negative? || count_long > MAXIMUM_RESIDUAL_COUNT
          raise InvalidArgumentError, "Latent count out of range: #{count_long}"
        end
        count = count_long
        residuals = []
        return residuals if count.zero?

        weights = normalized_weights(model)
        total = weights.sum
        decoder = ArithmeticCodingEngine::Decoder.new(input)
        count.times do
          value = decoder.value(total)
          cumulative = 0
          symbol = nil
          weights.each_with_index do |weight, candidate|
            next_value = cumulative + weight
            if value < next_value
              symbol = candidate
              decoder.update(cumulative, next_value, total)
              break
            end
            cumulative = next_value
          end
          if symbol.nil?
            raise InvalidArgumentError, "Latent entropy model failed to decode symbol."
          end

          residuals << ZigZagUtil.zigzag_decode(symbol, 32)
        end
        residuals
      end

      private

      def validate_paired_arrays(left, right, message)
        if left.nil? || right.nil? || !left.respond_to?(:length) || !right.respond_to?(:length) ||
           left.length != right.length
          raise InvalidArgumentError, message
        end
      end

      def validate_step_size(step_size)
        unless step_size.is_a?(Numeric)
          raise InvalidArgumentError, "Step size must be positive and finite."
        end

        step = step_size.to_f
        if step.nan? || step.infinite? || step <= 0.0
          raise InvalidArgumentError, "Step size must be positive and finite."
        end
        step
      end

      def quantize_values(values, step)
        values.map do |value|
          number = value.is_a?(Numeric) ? value.to_f : nil
          if number.nil? || number.nan? || number.infinite?
            raise InvalidArgumentError, "Value must be finite: #{value.inspect}"
          end

          quantized = java_round(number / step)
          if quantized < -(1 << 31) || quantized > (1 << 31) - 1
            raise InvalidArgumentError, "Quantized value out of range: #{quantized}"
          end

          quantized
        end
      end

      def java_round(value)
        return 0 if value.nan?
        return (1 << 63) - 1 if value >= 9_223_372_036_854_775_808.0
        return -(1 << 63) if value <= -9_223_372_036_854_775_808.0

        (value + 0.5).floor
      end

      def read_predicted(input, predictions, step_size, model)
        residuals = read_residuals(input, model)
        if residuals.length != predictions.length
          raise InvalidArgumentError, "Latent residual count does not match predictions."
        end

        reconstruct(residuals, predictions, step_size)
      end

      def normalized_weights(model)
        unless model.respond_to?(:alphabet_size) && model.respond_to?(:probability)
          raise InvalidArgumentError, "Model must implement alphabet_size and probability."
        end

        alphabet_size = model.alphabet_size
        unless alphabet_size.is_a?(Integer) && alphabet_size >= 1 && alphabet_size <= (1 << 16)
          raise InvalidArgumentError, "Unsupported latent alphabet size: #{alphabet_size}"
        end

        weights = []
        total = 0
        alphabet_size.times do |symbol|
          probability = model.probability(symbol)
          unless probability.is_a?(Numeric)
            raise InvalidArgumentError, "Invalid latent probability for symbol: #{symbol}"
          end

          probability = probability.to_f
          if probability.nan? || probability.infinite? || probability.negative?
            raise InvalidArgumentError, "Invalid latent probability for symbol: #{symbol}"
          end

          rounded = java_round(probability * WEIGHT_SCALE)
          weight = rounded < 1 ? 1 : rounded
          weights << weight
          total += weight
        end
        if total <= 0 || total > MAXIMUM_WEIGHT_TOTAL
          raise InvalidArgumentError, "Latent model total weight out of range."
        end

        weights
      end
    end
  end
end
