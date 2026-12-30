# frozen_string_literal: true

module DCP
  # Big-endian 32-bit I/O and count validation shared by graphics stream transforms.
  module GraphicsTransformSupport
    module_function

    def checked_count(hint, output, input)
      if output.nil? || input.nil?
        raise InvalidArgumentError, "Output and input streams must not be null."
      end
      if hint.nil? || !hint.is_a?(Integer) || hint.negative?
        raise InvalidArgumentError, "Transform count hint must be non-negative."
      end

      hint
    end

    def read_int(input)
      value = 0
      4.times do
        value = (value << 8) | (input.read_byte & 0xFF)
      end
      value
    end

    def write_int(output, value)
      4.times do |index|
        output.write_byte((value >> (8 * (3 - index))) & 0xFF)
      end
      nil
    end

    def read_float(input)
      raw = read_int(input)
      [raw].pack("N").unpack1("g")
    end

    def write_float(output, value)
      raw = [value].pack("g").unpack1("N")
      write_int(output, raw)
    end
  end
end
