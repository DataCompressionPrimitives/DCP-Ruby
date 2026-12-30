# frozen_string_literal: true

module DCP
  module BitStreamCodecSupport
    INT_MAX = (1 << 31) - 1

    module_function

    def write_unsigned(bit_output_stream, value, size_in_bits)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      if size_in_bits <= Constants::BITS_IN_A_LONG - 1
        UnsignedInteger.new(value, size_in_bits).write_to(bit_output_stream)
      elsif size_in_bits == Constants::BITS_IN_A_LONG
        BitUtil.write_unsigned_long(bit_output_stream, value, size_in_bits)
      else
        BigUnsignedInteger.new(value, size_in_bits).write_to(bit_output_stream)
      end
      nil
    end

    def read_unsigned(bit_input_stream, size_in_bits)
      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      if size_in_bits <= Constants::BITS_IN_A_LONG - 1
        UnsignedInteger.read_from(bit_input_stream, size_in_bits).value
      elsif size_in_bits == Constants::BITS_IN_A_LONG
        BitUtil.read_unsigned_long(bit_input_stream, size_in_bits)
      else
        BitUtil.to_signed_64(BigUnsignedInteger.read_from(bit_input_stream, size_in_bits).value)
      end
    end

    def write_fixed_width(bit_output_stream, values_or_value, width, offset = 0, count = nil)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      if values_or_value.is_a?(Integer)
        validate_fixed_width(width)
        BitUtil.write_unsigned_long(bit_output_stream, values_or_value, width)
        return nil
      end

      raise InvalidArgumentError, "Values must not be null." if values_or_value.nil?

      validate_fixed_width(width)
      length = values_or_value.length
      actual_count = count.nil? ? length - offset : count
      validate_range(length, offset, actual_count)
      actual_count.times do |index|
        BitUtil.write_unsigned_long(bit_output_stream, values_or_value[offset + index], width)
      end
      nil
    end

    def read_fixed_width(bit_input_stream, count_or_values, width = nil, offset = 0, count = nil)
      if width.nil?
        raise InvalidArgumentError, "Width must be an integer." unless count_or_values.is_a?(Integer)
        raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

        validate_fixed_width(count_or_values)
        return BitUtil.read_unsigned_long(bit_input_stream, count_or_values)
      end

      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      if count_or_values.is_a?(Integer)
        value_count = count_or_values
        raise InvalidArgumentError, "Negative value count: #{value_count}" if value_count.negative?

        validate_fixed_width(width)
        return Array.new(value_count) { BitUtil.read_unsigned_long(bit_input_stream, width) }
      end

      raise InvalidArgumentError, "Values must not be null." if count_or_values.nil?

      validate_fixed_width(width)
      length = count_or_values.length
      actual_count = count.nil? ? length - offset : count
      validate_range(length, offset, actual_count)
      actual_count.times do |index|
        count_or_values[offset + index] = BitUtil.read_unsigned_long(bit_input_stream, width)
      end
      nil
    end

    def write_signed(bit_output_stream, value, size_in_bits)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      SignedInteger.new(value, size_in_bits).write_to(bit_output_stream)
      nil
    end

    def read_signed(bit_input_stream, size_in_bits)
      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      SignedInteger.read_from(bit_input_stream, size_in_bits).value
    end

    def checked_int_length(hint, codec_name)
      if hint.nil? || hint.negative?
        raise InvalidArgumentError, "#{codec_name} length hint must be non-negative."
      end
      if hint > INT_MAX
        raise InvalidArgumentError, "#{codec_name} length hint exceeds #{INT_MAX}. Value: #{hint}"
      end

      hint
    end

    def read_bytes(bit_input_stream, count)
      raise InvalidArgumentError, "Negative byte count: #{count}" if count.negative?
      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      bit_input_stream.read_bytes(count)
    end

    def write_int(bit_output_stream, value)
      write_signed(bit_output_stream, value, Constants::BITS_IN_AN_INT)
    end

    def read_int(bit_input_stream)
      read_signed(bit_input_stream, Constants::BITS_IN_AN_INT)
    end

    def write_double(bit_output_stream, value)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      Decimal.new(value).write_to(bit_output_stream)
      nil
    end

    def read_double(bit_input_stream)
      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      Decimal.read_from(bit_input_stream).double_value
    end

    def write_doubles(bit_output_stream, values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?

      write_int(bit_output_stream, values.length)
      values.each { |value| write_double(bit_output_stream, value) }
      nil
    end

    def read_doubles(bit_input_stream)
      count = read_int(bit_input_stream)
      raise InvalidArgumentError, "Negative value count: #{count}" if count.negative?

      Array.new(count) { read_double(bit_input_stream) }
    end

    def write_bytes(bit_output_stream, bytes)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?
      raise InvalidArgumentError, "Bytes must not be null." if bytes.nil?

      bit_output_stream.write_bytes(bytes)
      nil
    end

    def write_little_endian(bit_output_stream, value, byte_count)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      validate_byte_count(byte_count)
      unsigned = BitUtil.to_unsigned_64(value)
      byte_count.times do |byte_iter|
        bit_output_stream.write_byte((unsigned >> (Constants::BITS_IN_A_BYTE * byte_iter)) & 0xFF)
      end
      nil
    end

    def read_little_endian(bit_input_stream, byte_count)
      raise InvalidArgumentError, "BitInputStream must not be null." if bit_input_stream.nil?

      validate_byte_count(byte_count)
      value = 0
      byte_count.times do |byte_iter|
        value |= (bit_input_stream.read_byte & 0xFF) << (Constants::BITS_IN_A_BYTE * byte_iter)
      end
      BitUtil.to_signed_64(value)
    end

    def validate_byte_count(byte_count)
      return if byte_count >= 0 && byte_count <= Constants::BYTES_IN_A_LONG

      raise InvalidArgumentError,
            "Byte count must be in range 0-#{Constants::BYTES_IN_A_LONG}. Byte count: #{byte_count}"
    end

    def validate_fixed_width(width)
      return if width >= 0 && width <= Constants::BITS_IN_A_LONG

      raise InvalidArgumentError,
            "Fixed width must be in range 0-#{Constants::BITS_IN_A_LONG}. Width: #{width}"
    end

    def validate_range(length, offset, count)
      return if offset >= 0 && count >= 0 && offset <= length - count

      raise InvalidArgumentError, "Invalid range. Offset: #{offset}, count: #{count}, length: #{length}"
    end

    private_class_method :validate_byte_count, :validate_fixed_width, :validate_range
  end
end
