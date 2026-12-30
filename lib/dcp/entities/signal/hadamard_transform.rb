# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module HadamardTransform
    module_function

    def forward(input)
      transform(input)
    end

    def inverse(input)
      transform(input)
    end

    def transform(input)
      raise InvalidArgumentError, "Input must not be null." if input.nil?

      length = input.length
      return [] if length.zero?
      if (length & (length - 1)) != 0
        raise InvalidArgumentError, "Hadamard length must be a power of two: #{length}"
      end

      result = input.map(&:to_f)
      span = 1
      while span < length
        offset = 0
        while offset < length
          span.times do |index|
            first = result[offset + index]
            second = result[offset + index + span]
            result[offset + index] = first + second
            result[offset + index + span] = first - second
          end
          offset += span << 1
        end
        span <<= 1
      end
      normalization = Math.sqrt(1.0 / length)
      length.times { |index| result[index] *= normalization }
      result
    end
    private_class_method :transform
  end
end
