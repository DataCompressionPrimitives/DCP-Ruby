# frozen_string_literal: true

module DCP
  class SignedInteger
    attr_reader :size_in_bits

    def initialize(value = 0, size_in_bits = nil)
      if size_in_bits.nil?
        size_in_bits = value
        value = 0
      end
      @is_negative = value < 0
      unsigned_value = @is_negative ? -value : value
      size_in_bits_unsigned = size_in_bits - 1
      needed_size_in_bits = EntropyUtil.find_size_of_bits_to_hold(unsigned_value)
      if needed_size_in_bits > size_in_bits_unsigned
        raise InvalidArgumentError,
              "Size too small to Hold Value. NeededSize: #{needed_size_in_bits} " \
              "SizeUnsigned: #{size_in_bits_unsigned}"
      end

      @size_in_bits = size_in_bits
      @unsigned_integer = UnsignedInteger.new(unsigned_value, size_in_bits_unsigned)
    end

    def self.read_from(bit_input_stream, size_in_bits)
      new(0, size_in_bits)
      is_negative = Boolean.read_from(bit_input_stream).value
      read_integer = UnsignedInteger.read_from(bit_input_stream, size_in_bits - 1)
      unsigned_value = read_integer.value
      integral_value = is_negative ? -unsigned_value : unsigned_value
      new(integral_value, read_integer.size_in_bits + 1)
    end

    def value
      unsigned_value = @unsigned_integer.value
      @is_negative ? -unsigned_value : unsigned_value
    end

    def is_negative
      @is_negative
    end
    alias negative? is_negative

    def write_to(bit_output_stream)
      Boolean.new(@is_negative).write_to(bit_output_stream)
      @unsigned_integer.write_to(bit_output_stream)
      nil
    end

    def to_i
      value
    end

    def to_s
      value.to_s
    end

    def inspect
      "#<DCP::SignedInteger value=#{value} size_in_bits=#{@size_in_bits}>"
    end

    def ==(other)
      case other
      when SignedInteger
        value == other.value
      when Numeric
        value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      value.hash
    end
  end
end
