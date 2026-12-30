# frozen_string_literal: true

module DCP
  class UnsignedInteger
    include Enumerable

    attr_reader :value, :size_in_bits

    def initialize(value = 0, size_in_bits = nil)
      if size_in_bits.nil?
        size_in_bits = value
        value = 0
      end
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value < 0

      maximum_value = EntropyUtil.find_maximum_value_representible(size_in_bits)
      if value > maximum_value
        raise InvalidArgumentError,
              "Value cannot be greater than Maximum: #{maximum_value}. Value: #{value}"
      end

      @value = value
      @size_in_bits = size_in_bits
    end

    def self.from_bits(bits, size_in_bits)
      max_size_in_bits = Constants::BITS_IN_A_INTEGER - 1
      if size_in_bits > max_size_in_bits
        raise InvalidArgumentError,
              "Given Size cannot be greater than Maximum: #{max_size_in_bits}. Size: #{size_in_bits}"
      end
      raise InvalidArgumentError, "Size cannot be negative. Size: #{size_in_bits}" if size_in_bits < 0

      integral_value = 0
      mask = 1 << size_in_bits
      bits.each do |bit|
        mask >>= 1
        integral_value |= mask if Bit.from_bool(bit).true?
      end
      new(integral_value, size_in_bits)
    end

    def self.read_from(bit_input_stream, size_in_bits)
      EntropyUtil.find_maximum_value_representible(size_in_bits)
      from_bits(bit_input_stream.read_bits(size_in_bits), size_in_bits)
    end

    def write_to(bit_output_stream)
      bit_output_stream.write_bits(self)
      nil
    end

    def each
      return to_enum(:each) unless block_given?

      mask = 1 << @size_in_bits
      while mask != 1
        mask >>= 1
        yield((@value & mask).zero? ? Bit::FALSE : Bit::TRUE)
      end
      self
    end

    def to_i
      @value
    end

    def to_s
      @value.to_s
    end

    def inspect
      "#<DCP::UnsignedInteger value=#{@value} size_in_bits=#{@size_in_bits}>"
    end

    def ==(other)
      case other
      when UnsignedInteger
        @value == other.value
      when Numeric
        @value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      @value.hash
    end
  end
end
