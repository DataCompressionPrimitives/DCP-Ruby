# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module TopKSparseDeltaCodec
    class Result
      attr_reader :length, :indices, :values, :residual

      def initialize(length, indices, values, residual)
        @length = length
        @indices = indices.dup.freeze
        @values = values.dup.freeze
        @residual = residual.dup.freeze
        freeze
      end
    end

    module_function

    def encode(gradient, top_k)
      raise InvalidArgumentError, "Gradient must not be null." if gradient.nil?
      if top_k < 0 || top_k > gradient.length
        raise InvalidArgumentError, "Top-k out of range. k: #{top_k} Size: #{gradient.length}"
      end

      float_gradient = gradient.map { |value| LossyNumericSupport.to_f32(value.to_f) }
      residual = float_gradient.dup
      indices = Array.new(top_k, 0)
      values = Array.new(top_k, 0.0)
      selected = Array.new(float_gradient.length, false)
      top_k.times do |slot|
        best = -1
        best_abs = 0.0
        float_gradient.each_with_index do |value, index|
          next if selected[index]

          magnitude = value.abs
          if best.negative? || magnitude > best_abs
            best_abs = magnitude
            best = index
          end
        end
        raise InvalidArgumentError, "Top-k selection could not find an entry." if best.negative?

        selected[best] = true
        indices[slot] = best
        values[slot] = float_gradient[best]
        residual[best] = 0.0
      end
      Result.new(float_gradient.length, indices, values, residual)
    end

    def decode(result)
      raise InvalidArgumentError, "Result must not be null." if result.nil?

      dense = Array.new(result.length, 0.0)
      result.indices.each_with_index do |index, slot|
        dense[index] = result.values[slot]
      end
      dense
    end
  end
end
