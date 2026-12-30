# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module DifferentialTransformer
    module_function

    def transform(values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?

      previous = 0.0
      values.map do |value|
        float_value = value.to_f
        delta = float_value - previous
        previous = float_value
        delta
      end
    end

    def inverse(deltas)
      raise InvalidArgumentError, "Deltas must not be null." if deltas.nil?

      running = 0.0
      deltas.map do |delta|
        running += delta.to_f
        running
      end
    end

    def write_to(out, values)
      deltas = transform(values)
      BitStreamCodecSupport.write_doubles(out, deltas)
      nil
    end

    def read_from(in_stream)
      inverse(BitStreamCodecSupport.read_doubles(in_stream))
    end
  end
end
