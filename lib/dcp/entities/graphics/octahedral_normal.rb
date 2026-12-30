# frozen_string_literal: true

module DCP
  # Octahedral unit-normal mapping with configurable per-component quantization.
  module OctahedralNormal
    MINIMUM_BITS = 2
    MAXIMUM_BITS = 15
    DEFAULT_BITS = 10

    module_function

    def pack(x, y, z, bits = DEFAULT_BITS)
      validate_bits(bits)
      unless finite?(x) && finite?(y) && finite?(z)
        raise InvalidArgumentError, "Normal components must be finite."
      end

      x = x.to_f
      y = y.to_f
      z = z.to_f
      length = x.abs + y.abs + z.abs
      if length == 0.0
        return pack_coordinates(0.0, 0.0, bits)
      end

      oct_x = x / length
      oct_y = y / length
      if z < 0.0
        old_x = oct_x
        oct_x = (1.0 - oct_y.abs) * sign(old_x)
        oct_y = (1.0 - old_x.abs) * sign(oct_y)
      end
      pack_coordinates(oct_x, oct_y, bits)
    end

    def unpack(packed, bits = DEFAULT_BITS)
      validate_bits(bits)
      mask = (1 << bits) - 1
      qx = packed & mask
      qy = (packed >> bits) & mask
      x = ((qx.to_f / mask) * 2.0) - 1.0
      y = ((qy.to_f / mask) * 2.0) - 1.0
      z = 1.0 - x.abs - y.abs
      if z < 0.0
        old_x = x
        x = (1.0 - y.abs) * sign(old_x)
        y = (1.0 - old_x.abs) * sign(y)
      end
      length = Math.sqrt((x * x) + (y * y) + (z * z))
      return [0.0, 0.0, 1.0] if length == 0.0

      [x / length, y / length, z / length]
    end

    def pack_coordinates(oct_x, oct_y, bits)
      mask = (1 << bits) - 1
      qx = java_round((oct_x + 1.0) * 0.5 * mask)
      qy = java_round((oct_y + 1.0) * 0.5 * mask)
      qx = [0, [mask, qx].min].max
      qy = [0, [mask, qy].min].max
      qx | (qy << bits)
    end

    def validate_bits(bits)
      unless bits.is_a?(Integer) && bits >= MINIMUM_BITS && bits <= MAXIMUM_BITS
        raise InvalidArgumentError,
              "Octahedral bits must be in range #{MINIMUM_BITS}-#{MAXIMUM_BITS}: #{bits}"
      end
    end

    def sign(value)
      value >= 0.0 ? 1.0 : -1.0
    end

    def java_round(value)
      (value + 0.5).floor
    end

    def finite?(value)
      value.is_a?(Numeric) && value.to_f.finite?
    end

    private_class_method :pack_coordinates, :validate_bits, :sign, :java_round, :finite?
  end
end
