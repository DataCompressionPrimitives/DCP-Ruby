# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module WaveGenerator
    module_function

    def generate_sine(samples, frequency, sample_rate, amplitude)
      validate(samples, frequency, sample_rate)
      Array.new(samples) do |index|
        amplitude * Math.sin(2.0 * Math::PI * frequency * index / sample_rate)
      end
    end

    def generate_square(samples, frequency, sample_rate, amplitude)
      validate(samples, frequency, sample_rate)
      Array.new(samples) do |index|
        raw = frequency * index / sample_rate
        phase = raw - raw.floor
        phase < 0.5 ? amplitude : -amplitude
      end
    end

    def generate_triangle(samples, frequency, sample_rate, amplitude)
      validate(samples, frequency, sample_rate)
      Array.new(samples) do |index|
        phase = (frequency * index / sample_rate) % 1.0
        phase += 1.0 if phase.negative?
        amplitude * (phase < 0.5 ? (4.0 * phase - 1.0) : (3.0 - 4.0 * phase))
      end
    end

    def validate(samples, frequency, sample_rate)
      raise InvalidArgumentError, "Samples cannot be negative: #{samples}" if samples < 0
      unless sample_rate.is_a?(Numeric) && sample_rate.to_f.positive? && sample_rate.to_f.finite?
        raise InvalidArgumentError, "Sample rate must be positive and finite."
      end
      unless frequency.is_a?(Numeric) && frequency.to_f.finite?
        raise InvalidArgumentError, "Frequency must be finite."
      end
    end
    private_class_method :validate
  end
end
