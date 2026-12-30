# frozen_string_literal: true

module DCP
  # 3D Morton (Z-order) encoding, decoding and stable index sorting for non-negative
  # 21-bit coordinates.
  module Morton3D
    BITS_PER_COORDINATE = 21
    MAXIMUM_COORDINATE = (1 << BITS_PER_COORDINATE) - 1

    module_function

    def encode(x, y, z)
      validate_coordinate(x)
      validate_coordinate(y)
      validate_coordinate(z)
      code = 0
      BITS_PER_COORDINATE.times do |bit|
        shift = bit * 3
        code |= ((x >> bit) & 1) << shift
        code |= ((y >> bit) & 1) << (shift + 1)
        code |= ((z >> bit) & 1) << (shift + 2)
      end
      code
    end

    def decode(code)
      raise InvalidArgumentError, "Morton code must be non-negative." if code < 0

      x = 0
      y = 0
      z = 0
      BITS_PER_COORDINATE.times do |bit|
        shift = bit * 3
        x |= ((code >> shift) & 1) << bit
        y |= ((code >> (shift + 1)) & 1) << bit
        z |= ((code >> (shift + 2)) & 1) << bit
      end
      [x, y, z]
    end

    # Returns indices sorted by Morton code (stable on equal codes) without mutating inputs.
    def sort_order(x, y, z)
      if x.nil? || y.nil? || z.nil?
        raise InvalidArgumentError, "Coordinate arrays must not be null."
      end
      if x.length != y.length || x.length != z.length
        raise InvalidArgumentError, "Coordinate arrays must have equal lengths."
      end

      keys = Array.new(x.length) { |index| encode(x[index], y[index], z[index]) }
      (0...x.length).sort_by { |index| [keys[index], index] }
    end

    def validate_coordinate(coordinate)
      return if coordinate.is_a?(Integer) && coordinate >= 0 && coordinate <= MAXIMUM_COORDINATE

      raise InvalidArgumentError,
            "Morton coordinate out of range 0-#{MAXIMUM_COORDINATE}: #{coordinate}"
    end
    private_class_method :validate_coordinate
  end
end
