# frozen_string_literal: true

module DCP
  class BitBuffer
    include Enumerable

    attr_reader :size_in_bits

    def initialize(size_in_bits)
      raise InvalidArgumentError, "Size should be >0. Size: #{size_in_bits}" if size_in_bits <= 0

      @bits = Array.new(size_in_bits, 0)
      @size_in_bits = size_in_bits
    end

    def self.from_bits(bits, size_in_bits)
      buffer = new(size_in_bits)
      bits.each_with_index do |bit, index|
        break if index >= size_in_bits

        buffer[index] = bit
      end
      buffer
    end

    def self.from_string(bit_string)
      raise InvalidArgumentError, "Size should be >0. Size: 0" if bit_string.empty?

      buffer = new(bit_string.length)
      bit_string.each_char.with_index { |char, index| buffer[index] = Bit.from_str(char) }
      buffer
    end

    def [](index)
      index += @size_in_bits if index.negative?
      raise IndexOutOfBoundsError, "Index out of bounds. Index: #{index}, Size: #{@size_in_bits}" unless valid_index?(index)

      @bits[index].zero? ? Bit::FALSE : Bit::TRUE
    end

    def []=(index, value)
      index += @size_in_bits if index.negative?
      raise IndexOutOfBoundsError, "Index out of bounds. Index: #{index}, Size: #{@size_in_bits}" unless valid_index?(index)

      @bits[index] = Bit.from_bool(value).to_i
    end

    def each
      return to_enum(:each) unless block_given?

      @bits.each { |value| yield(value.zero? ? Bit::FALSE : Bit::TRUE) }
      self
    end

    def length
      @size_in_bits
    end
    alias size length

    def to_s
      @bits.join
    end

    def inspect
      "DCP::BitBuffer(#{to_s.inspect})"
    end

    def ==(other)
      other.is_a?(BitBuffer) && @bits == other.instance_variable_get(:@bits)
    end

    def sub_buffer(start_index, end_index_exclusive = @size_in_bits)
      raise IndexOutOfBoundsError, "Start Index out of bounds. StartIndex: #{start_index}" if start_index.negative?
      raise IndexOutOfBoundsError, "End Index out of bounds. EndIndex: #{end_index_exclusive}" if end_index_exclusive > @size_in_bits
      raise IndexOutOfBoundsError, "Start Index out of bounds. StartIndex: #{start_index}" if start_index > end_index_exclusive

      self.class.from_bits(@bits[start_index...end_index_exclusive], end_index_exclusive - start_index)
    end

    def append(other, append_size_in_bits = nil)
      append_bits = other.respond_to?(:to_a) ? other.to_a : other
      append_size_in_bits ||= append_bits.length
      combined = @bits + append_bits.first(append_size_in_bits).map { |bit| Bit.from_bool(bit).to_i }
      combined += Array.new(append_size_in_bits - append_bits.length, 0) if append_size_in_bits > append_bits.length
      self.class.from_bits(combined, combined.length)
    end

    private

    def valid_index?(index)
      index >= 0 && index < @size_in_bits
    end
  end
end
