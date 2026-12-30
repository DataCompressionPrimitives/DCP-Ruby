# frozen_string_literal: true

module DCP
  # Order-2 real spherical-harmonic lightmap probe with 9 immutable coefficients.
  class SphericalHarmonicProbe
    COEFFICIENT_COUNT = 9

    def initialize(coefficients)
      if coefficients.nil? || !coefficients.respond_to?(:length) ||
         coefficients.length != COEFFICIENT_COUNT
        raise InvalidArgumentError, "Spherical-harmonic probe requires 9 coefficients."
      end

      @coefficients = coefficients.map do |coefficient|
        unless coefficient.is_a?(Numeric) && coefficient.to_f.finite?
          raise InvalidArgumentError, "Probe coefficients must be finite."
        end

        coefficient.to_f
      end.freeze
    end

    def coefficients
      @coefficients.dup
    end

    # Evaluates irradiance along a direction; the direction is normalized internally.
    def evaluate(x, y, z)
      unless [x, y, z].all? { |value| value.is_a?(Numeric) && value.to_f.finite? }
        raise InvalidArgumentError, "Probe direction must be finite."
      end

      x = x.to_f
      y = y.to_f
      z = z.to_f
      length = Math.sqrt((x * x) + (y * y) + (z * z))
      raise InvalidArgumentError, "Probe direction must be non-zero." if length == 0.0

      nx = x / length
      ny = y / length
      nz = z / length
      c = @coefficients
      value = c[0] * 0.28209479177387814
      value += c[1] * 0.4886025119029199 * ny
      value += c[2] * 0.4886025119029199 * nz
      value += c[3] * 0.4886025119029199 * nx
      value += c[4] * 1.0925484305920792 * nx * ny
      value += c[5] * 1.0925484305920792 * ny * nz
      value += c[6] * 0.31539156525252005 * ((3.0 * nz * nz) - 1.0)
      value += c[7] * 1.0925484305920792 * nx * nz
      value += c[8] * 0.5462742152960396 * ((nx * nx) - (ny * ny))
      value
    end

    def ==(other)
      other.is_a?(SphericalHarmonicProbe) && @coefficients == other.coefficients
    end
    alias eql? ==

    def hash
      @coefficients.hash
    end
  end
end
