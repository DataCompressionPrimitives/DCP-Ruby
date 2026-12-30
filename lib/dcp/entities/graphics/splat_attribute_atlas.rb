# frozen_string_literal: true

module DCP
  # Immutable 2D splat attribute atlas with per-channel wavelet forward/inverse transforms.
  class SplatAttributeAtlas
    attr_reader :width, :height, :channels

    def initialize(width, height, channels, planes)
      raise InvalidArgumentError, "Atlas dimensions must be positive." if width <= 0 || height <= 0
      raise InvalidArgumentError, "Atlas channel count must be positive." if channels <= 0
      if planes.nil? || !planes.respond_to?(:length) || planes.length != channels
        raise InvalidArgumentError, "Atlas plane count must match channels."
      end

      pixels = width * height
      @width = width
      @height = height
      @channels = channels
      @planes = planes.map do |plane|
        if plane.nil? || !plane.respond_to?(:length) || plane.length != pixels
          raise InvalidArgumentError, "Atlas plane has invalid length."
        end

        plane.map(&:to_f).freeze
      end.freeze
    end

    def self.from_splats(splats)
      raise InvalidArgumentError, "Splats must not be null." if splats.nil?

      width = 1
      width <<= 1 while width * width < [1, splats.length].max
      height = [1, (splats.length + width - 1) / width].max
      planes = Array.new(10) { Array.new(width * height, 0.0) }
      splats.each_with_index do |splat, index|
        raise InvalidArgumentError, "Splat must not be null." if splat.nil?

        position = splat.position
        scale = splat.scale
        harmonics = splat.spherical_harmonics
        3.times do |axis|
          planes[axis][index] = position[axis]
          planes[3 + axis][index] = scale[axis]
        end
        planes[6][index] = splat.opacity
        [3, harmonics.length].min.times do |harmonic|
          planes[7 + harmonic][index] = harmonics[harmonic]
        end
      end
      new(width, height, 10, planes)
    end

    def plane(channel)
      if channel < 0 || channel >= @channels
        raise IndexOutOfBoundsError, "Atlas channel out of range: #{channel}"
      end

      @planes[channel].dup
    end

    def wavelet_forward
      transform(true)
    end

    def wavelet_inverse
      transform(false)
    end

    def transform(forward)
      result = @planes.map do |plane|
        if (plane.length & 1) != 0
          plane
        else
          transformed = forward ? self.class.lift53_forward(plane) : self.class.lift53_inverse(plane)
          transformed.map(&:to_f).freeze
        end
      end
      self.class.new(@width, @height, @channels, result)
    end
    private :transform

    # Local CDF 5/3 float lifting matching DCP::DiscreteWaveletTransform reference.
    def self.lift53_forward(input)
      half = input.length / 2
      even = Array.new(half) { |index| input[2 * index].to_f }
      odd = Array.new(half) { |index| input[(2 * index) + 1].to_f }
      half.times do |index|
        odd[index] -= 0.5 * (even[index] + even[(index + 1) % half])
      end
      half.times do |index|
        even[index] += 0.25 * (odd[(index - 1 + half) % half] + odd[index])
      end
      even + odd
    end

    def self.lift53_inverse(input)
      half = input.length / 2
      even = Array.new(half) { |index| input[index].to_f }
      odd = Array.new(half) { |index| input[half + index].to_f }
      half.times do |index|
        even[index] -= 0.25 * (odd[(index - 1 + half) % half] + odd[index])
      end
      half.times do |index|
        odd[index] += 0.5 * (even[index] + even[(index + 1) % half])
      end
      result = Array.new(input.length)
      half.times do |index|
        result[2 * index] = even[index]
        result[(2 * index) + 1] = odd[index]
      end
      result
    end
  end
end
