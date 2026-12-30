# frozen_string_literal: true

module DCP
  # Self-describing SerDe for common Ruby scalar values using bit-stream primitives.
  #
  # Text strings use the UTF-8 string tag; binary (+ASCII-8BIT+) strings use the
  # bytes tag, mirroring the Java/Python +String+ / +byte[]+ distinction.
  module ObjectSerDe
    TAG_NULL = 0
    TAG_BOOLEAN = 1
    TAG_INTEGER = 2
    TAG_LONG = 3
    TAG_DOUBLE = 4
    TAG_STRING = 5
    TAG_BYTES = 6

    LONG_VALUE_BITS = Constants::BITS_IN_A_LONG + 1
    INT_MIN = -(1 << 31)
    INT_MAX = (1 << 31) - 1
    LONG_MIN = -(1 << 63)
    LONG_MAX = (1 << 63) - 1
    MAXIMUM_LENGTH = (1 << 31) - 1

    module_function

    def write_to(bit_output_stream, value)
      encode_value(bit_output_stream, value)
      nil
    rescue InvalidArgumentError
      raise
    rescue StandardError
      raise InvalidArgumentError, "Unable to encode object."
    end

    def encode_value(bit_output_stream, value)
      if value.nil?
        write_tag(bit_output_stream, TAG_NULL)
      elsif value == true || value == false
        write_tag(bit_output_stream, TAG_BOOLEAN)
        Boolean.new(value).write_to(bit_output_stream)
      elsif value.is_a?(Integer)
        encode_integer(bit_output_stream, value)
      elsif value.is_a?(Float)
        write_tag(bit_output_stream, TAG_DOUBLE)
        Decimal.new(value).write_to(bit_output_stream)
      elsif value.is_a?(String)
        encode_string(bit_output_stream, value)
      else
        raise InvalidArgumentError, "Unsupported object type: #{value.class}"
      end
      nil
    end
    private_class_method :encode_value

    def encode_integer(bit_output_stream, value)
      if value >= INT_MIN && value <= INT_MAX
        write_tag(bit_output_stream, TAG_INTEGER)
        SignedInteger.new(value, Constants::BITS_IN_AN_INT + 1).write_to(bit_output_stream)
      elsif value >= LONG_MIN && value <= LONG_MAX
        write_tag(bit_output_stream, TAG_LONG)
        BigInteger.new(value, LONG_VALUE_BITS).write_to(bit_output_stream)
      else
        raise InvalidArgumentError, "Integer value out of range: #{value}"
      end
    end
    private_class_method :encode_integer

    def encode_string(bit_output_stream, value)
      if value.encoding == Encoding::BINARY
        bytes = value.b
        write_tag(bit_output_stream, TAG_BYTES)
      else
        bytes = value.encode(Encoding::UTF_8).b
        write_tag(bit_output_stream, TAG_STRING)
      end
      UnsignedInteger.new(bytes.bytesize, Constants::BITS_IN_AN_INT).write_to(bit_output_stream)
      BitStreamCodecSupport.write_bytes(bit_output_stream, bytes)
    end
    private_class_method :encode_string

    def write_tag(bit_output_stream, tag)
      UnsignedInteger.new(tag, Constants::BITS_IN_A_BYTE).write_to(bit_output_stream)
    end
    private_class_method :write_tag

    def read_from(bit_input_stream)
      decode_value(bit_input_stream)
    rescue InvalidArgumentError
      raise
    rescue StandardError
      raise InvalidArgumentError, "Encoded object truncated."
    end

    def decode_value(bit_input_stream)
      tag = UnsignedInteger.read_from(bit_input_stream, Constants::BITS_IN_A_BYTE).value
      case tag
      when TAG_NULL
        nil
      when TAG_BOOLEAN
        Boolean.read_from(bit_input_stream).value
      when TAG_INTEGER
        SignedInteger.read_from(bit_input_stream, Constants::BITS_IN_AN_INT + 1).value
      when TAG_LONG
        decode_long(bit_input_stream)
      when TAG_DOUBLE
        Decimal.read_from(bit_input_stream).double_value
      when TAG_STRING, TAG_BYTES
        decode_string_or_bytes(bit_input_stream, tag)
      else
        raise InvalidArgumentError, "Unknown object tag: #{tag}"
      end
    end
    private_class_method :decode_value

    def decode_long(bit_input_stream)
      decoded = BigInteger.read_from(bit_input_stream, LONG_VALUE_BITS).value
      if decoded < LONG_MIN || decoded > LONG_MAX
        raise InvalidArgumentError, "Encoded object truncated."
      end

      decoded
    end
    private_class_method :decode_long

    def decode_string_or_bytes(bit_input_stream, tag)
      length = UnsignedInteger.read_from(bit_input_stream, Constants::BITS_IN_AN_INT).value
      if length.negative? || length > MAXIMUM_LENGTH
        raise InvalidArgumentError, "Length out of range: #{length}"
      end

      data = BitStreamCodecSupport.read_bytes(bit_input_stream, length).b
      if tag == TAG_STRING
        data.force_encoding(Encoding::UTF_8).scrub
      else
        data
      end
    end
    private_class_method :decode_string_or_bytes
  end
end
