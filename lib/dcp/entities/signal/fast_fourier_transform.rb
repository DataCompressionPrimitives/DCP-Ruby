# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module FastFourierTransform
    module_function

    def forward(real, imaginary)
      transform(real, imaginary, false)
    end

    def inverse(real, imaginary)
      transform(real, imaginary, true)
    end

    def transform(real, imaginary, inverse)
      raise InvalidArgumentError, "Transform arrays must not be null." if real.nil? || imaginary.nil?
      raise InvalidArgumentError, "Real and imaginary arrays must have the same length." if real.length != imaginary.length

      length = real.length
      return nil if length.zero?
      if (length & (length - 1)) != 0
        raise InvalidArgumentError, "FFT length must be a power of two: #{length}"
      end

      reversed = 0
      length.times do |index|
        if index < reversed
          real[index], real[reversed] = real[reversed], real[index]
          imaginary[index], imaginary[reversed] = imaginary[reversed], imaginary[index]
        end
        bit = length >> 1
        while bit.positive? && (reversed & bit) != 0
          reversed ^= bit
          bit >>= 1
        end
        reversed ^= bit
      end

      half_length = length >> 1
      cosine = Array.new(half_length, 0.0)
      sine = Array.new(half_length, 0.0)
      direction = inverse ? 2.0 : -2.0
      half_length.times do |index|
        angle = direction * Math::PI * index / length
        cosine[index] = Math.cos(angle)
        sine[index] = Math.sin(angle)
      end

      span = 2
      while span <= length
        half = span >> 1
        twiddle_step = length / span
        offset = 0
        while offset < length
          half.times do |butterfly|
            even = offset + butterfly
            odd = even + half
            table_index = butterfly * twiddle_step
            twiddle_real = cosine[table_index]
            twiddle_imaginary = sine[table_index]
            odd_real = real[odd] * twiddle_real - imaginary[odd] * twiddle_imaginary
            odd_imaginary = real[odd] * twiddle_imaginary + imaginary[odd] * twiddle_real
            real[odd] = real[even] - odd_real
            imaginary[odd] = imaginary[even] - odd_imaginary
            real[even] += odd_real
            imaginary[even] += odd_imaginary
          end
          offset += span
        end
        span <<= 1
      end

      if inverse
        length.times do |index|
          real[index] /= length.to_f
          imaginary[index] /= length.to_f
        end
      end
      nil
    end
    private_class_method :transform
  end
end
