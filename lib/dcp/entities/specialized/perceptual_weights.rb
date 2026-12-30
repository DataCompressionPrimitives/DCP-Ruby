# frozen_string_literal: true

require_relative "../../errors"

module DCP
  class PerceptualWeights
    include Enumerable

    def initialize(weights)
      raise InvalidArgumentError, "Weights must not be null or empty." if weights.nil? || weights.empty?

      validated = weights.map do |weight|
        unless weight.is_a?(Numeric)
          raise InvalidArgumentError, "Perceptual weights must be positive and finite."
        end

        value = weight.to_f
        unless value.positive? && value.finite?
          raise InvalidArgumentError, "Perceptual weights must be positive and finite."
        end
        value
      end
      @weights = validated.freeze
      freeze
    end

    def self.linear(bin_count, low_frequency_weight, high_frequency_weight)
      raise InvalidArgumentError, "Bin count must be positive." if bin_count < 1
      unless low_frequency_weight.is_a?(Numeric) && low_frequency_weight.to_f.positive? &&
             low_frequency_weight.to_f.finite? &&
             high_frequency_weight.is_a?(Numeric) && high_frequency_weight.to_f.positive? &&
             high_frequency_weight.to_f.finite?
        raise InvalidArgumentError, "Endpoint weights must be positive and finite."
      end

      low = low_frequency_weight.to_f
      high = high_frequency_weight.to_f
      weights = Array.new(bin_count) do |bin|
        fraction = bin_count == 1 ? 0.0 : bin.to_f / (bin_count - 1)
        low + fraction * (high - low)
      end
      new(weights)
    end

    def size
      @weights.length
    end
    alias length size

    def each
      return to_enum(:each) unless block_given?

      @weights.each { |weight| yield weight }
      self
    end

    def [](bin)
      weight(bin)
    end

    def weight(bin)
      if bin < 0 || bin >= @weights.length
        raise IndexOutOfBoundsError, "Perceptual bin out of range: #{bin}"
      end

      @weights[bin]
    end

    def masking_threshold(bin, base_threshold)
      base_threshold / weight(bin)
    end

    def apply(coefficients)
      raise InvalidArgumentError, "Coefficients must not be null." if coefficients.nil?
      if coefficients.length != @weights.length
        raise InvalidArgumentError, "Coefficient count does not match perceptual weights."
      end

      @weights.length.times.map { |index| coefficients[index] * @weights[index] }
    end

    def inverse(weighted_coefficients)
      raise InvalidArgumentError, "Coefficients must not be null." if weighted_coefficients.nil?
      if weighted_coefficients.length != @weights.length
        raise InvalidArgumentError, "Coefficient count does not match perceptual weights."
      end

      @weights.length.times.map { |index| weighted_coefficients[index] / @weights[index] }
    end
  end
end
