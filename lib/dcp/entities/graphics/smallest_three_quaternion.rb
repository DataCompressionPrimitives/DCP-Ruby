# frozen_string_literal: true

module DCP
  # Smallest-three quaternion packing: 2 bits for the largest component index plus three
  # 10-bit quantized components.
  module SmallestThreeQuaternion
    COMPONENT_BITS = 10
    COMPONENT_MASK = (1 << COMPONENT_BITS) - 1
    COMPONENT_MAX = 1.0 / Math.sqrt(2.0)

    module_function

    def pack(x, y, z, w)
      validate_finite(x, y, z, w)
      x = x.to_f
      y = y.to_f
      z = z.to_f
      w = w.to_f
      norm = Math.sqrt((x * x) + (y * y) + (z * z) + (w * w))
      raise InvalidArgumentError, "Quaternion must have non-zero norm." if norm == 0.0

      components = [x / norm, y / norm, z / norm, w / norm]
      largest = 0
      (1...4).each do |index|
        if components[index].abs > components[largest].abs
          largest = index
        end
      end
      if components[largest] < 0.0
        (0...4).each { |index| components[index] = -components[index] }
      end

      packed = largest & 3
      shift = 2
      (0...4).each do |index|
        next if index == largest

        packed |= quantize(components[index]) << shift
        shift += COMPONENT_BITS
      end
      to_signed_32(packed)
    end

    def unpack(packed)
      largest = packed & 3
      components = [0.0, 0.0, 0.0, 0.0]
      sum_squares = 0.0
      shift = 2
      (0...4).each do |index|
        next if index == largest

        quantized = (packed >> shift) & COMPONENT_MASK
        value = dequantize(quantized)
        components[index] = value
        sum_squares += value * value
        shift += COMPONENT_BITS
      end
      components[largest] = Math.sqrt([0.0, 1.0 - sum_squares].max)
      components
    end

    def quantize(value)
      clamped = [[-COMPONENT_MAX, value].max, COMPONENT_MAX].min
      normalized = (clamped + COMPONENT_MAX) / (2.0 * COMPONENT_MAX)
      rounded = java_round(normalized * COMPONENT_MASK)
      [0, [COMPONENT_MASK, rounded].min].max
    end

    def dequantize(value)
      normalized = value.to_f / COMPONENT_MASK
      (normalized * (2.0 * COMPONENT_MAX)) - COMPONENT_MAX
    end

    def validate_finite(x, y, z, w)
      unless [x, y, z, w].all? { |value| value.is_a?(Numeric) && value.to_f.finite? }
        raise InvalidArgumentError, "Quaternion components must be finite."
      end
    end

    def java_round(value)
      (value + 0.5).floor
    end

    def to_signed_32(value)
      value &= 0xFFFFFFFF
      value >= (1 << 31) ? value - (1 << 32) : value
    end

    private_class_method :quantize, :dequantize, :validate_finite, :java_round, :to_signed_32
  end
end
