# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"
require_relative "group_wise_quantizer"

module DCP
  module MatryoshkaVectorQuantizer
    module_function

    def quantize(vector, prefix_dimensions, hint)
      raise InvalidArgumentError, "Vector must not be null." if vector.nil?
      if prefix_dimensions.nil? || prefix_dimensions.empty?
        raise InvalidArgumentError, "Prefix dimensions must not be null or empty."
      end
      raise InvalidArgumentError, "Progressive hint must not be null." if hint.nil?

      previous = 0
      allowed_layers = 0
      prefix_dimensions.each_with_index do |dimension, layer|
        if dimension <= previous || dimension > vector.length
          raise InvalidArgumentError, "Invalid prefix dimension at layer #{layer}: #{dimension}"
        end
        previous = dimension
        allowed_layers += 1 if quality_layer_allowed?(hint, layer)
      end
      float_vector = vector.map { |value| LossyNumericSupport.to_f32(value.to_f) }
      Array.new(allowed_layers) do |layer|
        dimension = prefix_dimensions[layer]
        prefix = float_vector[0, dimension]
        quantized = GroupWiseQuantizer.quantize(
          prefix, [dimension, 64].min, GroupWiseQuantizer::Format::INT4, 0
        )
        GroupWiseQuantizer.dequantize(quantized)
      end
    end

    def quality_layer_allowed?(hint, layer)
      if hint.respond_to?(:allows_quality_layer?)
        hint.allows_quality_layer?(layer)
      elsif hint.respond_to?(:allows_quality_layer)
        hint.allows_quality_layer(layer)
      elsif hint.is_a?(Integer)
        layer <= hint
      else
        raise InvalidArgumentError, "Progressive hint must respond to allows_quality_layer."
      end
    end
    private_class_method :quality_layer_allowed?
  end
end
