# frozen_string_literal: true

require_relative "../../errors"
require_relative "fast_fourier_transform"

module DCP
  module ModifiedDiscreteCosineTransform
    module_function

    def forward_fast(frame)
      coefficients = validate_frame(frame)
      return forward(frame) if (coefficients & (coefficients - 1)) != 0

      transform_length = 4 * coefficients
      real = Array.new(transform_length, 0.0)
      imaginary = Array.new(transform_length, 0.0)
      frame.length.times { |index| real[index] = frame[index].to_f }
      FastFourierTransform.forward(real, imaginary)
      spectrum = Array.new(coefficients, 0.0)
      coefficients.times do |k|
        bin = 2 * k + 1
        phase = Math::PI * (coefficients + 1) * bin / (4.0 * coefficients)
        spectrum[k] = real[bin] * Math.cos(phase) + imaginary[bin] * Math.sin(phase)
      end
      spectrum
    end

    def inverse_fast(spectrum)
      coefficients = validate_spectrum(spectrum)
      return inverse(spectrum) if (coefficients & (coefficients - 1)) != 0

      transform_length = 4 * coefficients
      real = Array.new(transform_length, 0.0)
      imaginary = Array.new(transform_length, 0.0)
      coefficients.times do |k|
        bin = 2 * k + 1
        phase = Math::PI * (coefficients + 1) * bin / (4.0 * coefficients)
        scaled = 4.0 * spectrum[k]
        cosine = Math.cos(phase)
        sine = Math.sin(phase)
        real[bin] = scaled * cosine
        imaginary[bin] = scaled * sine
        real[transform_length - bin] = scaled * cosine
        imaginary[transform_length - bin] = -scaled * sine
      end
      FastFourierTransform.inverse(real, imaginary)
      real[0, 2 * coefficients]
    end

    def forward(frame)
      coefficients = validate_frame(frame)
      spectrum = Array.new(coefficients, 0.0)
      scale = Math::PI / coefficients
      coefficients.times do |k|
        sum = 0.0
        frame.length.times do |n|
          sum += frame[n].to_f * Math.cos(scale * (n + 0.5 + coefficients / 2.0) * (k + 0.5))
        end
        spectrum[k] = sum
      end
      spectrum
    end

    def inverse(spectrum)
      coefficients = validate_spectrum(spectrum)
      frame = Array.new(2 * coefficients, 0.0)
      scale = Math::PI / coefficients
      normalization = 2.0 / coefficients
      frame.length.times do |n|
        sum = 0.0
        coefficients.times do |k|
          sum += spectrum[k].to_f * Math.cos(scale * (n + 0.5 + coefficients / 2.0) * (k + 0.5))
        end
        frame[n] = normalization * sum
      end
      frame
    end

    def sine_window(frame_length)
      raise InvalidArgumentError, "Window length must be positive." if frame_length <= 0

      Array.new(frame_length) do |index|
        Math.sin((Math::PI / frame_length) * (index + 0.5))
      end
    end

    def validate_frame(frame)
      if frame.nil? || frame.length.zero? || frame.length.odd?
        raise InvalidArgumentError, "MDCT frame length must be a positive even number."
      end

      frame.length / 2
    end
    private_class_method :validate_frame

    def validate_spectrum(spectrum)
      raise InvalidArgumentError, "MDCT spectrum must not be empty." if spectrum.nil? || spectrum.length.zero?

      spectrum.length
    end
    private_class_method :validate_spectrum
  end
end
