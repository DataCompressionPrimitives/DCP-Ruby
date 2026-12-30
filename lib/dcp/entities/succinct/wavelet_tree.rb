# frozen_string_literal: true

require_relative "rank_select_bit_vector"

module DCP
  # Wavelet tree over non-negative integers supporting access, rank, range counts
  # and quantiles.
  class WaveletTree
    include Enumerable

    class Node
      attr_reader :low, :high, :bits, :zero, :one

      def initialize(low, high, bits, zero, one)
        @low = low
        @high = high
        @bits = bits
        @zero = zero
        @one = one
      end

      def leaf?
        @low == @high
      end
    end
    private_constant :Node

    attr_reader :max_value

    def initialize(values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      unless values.respond_to?(:each)
        raise InvalidArgumentError, "Values must be iterable."
      end

      materialized = []
      maximum = 0
      values.each do |value|
        unless value.is_a?(Integer)
          raise InvalidArgumentError, "Wavelet values must be integers."
        end
        if value.negative?
          raise InvalidArgumentError, "Negative wavelet value: #{value}"
        end

        maximum = value if value > maximum
        materialized << value
      end
      @length = materialized.length
      @max_value = maximum
      @root = @length.zero? ? nil : build(materialized, 0, maximum)
    end

    def size
      @length
    end
    alias length size

    def empty?
      @length.zero?
    end

    def [](index)
      access(index)
    end

    def access(index)
      unless index.is_a?(Integer) && index >= 0 && index < @length
        raise IndexOutOfBoundsError, "Access index out of range: #{index}"
      end
      raise InvalidStateError, "Wavelet tree is empty." if @root.nil?

      node = @root
      position = index
      until node.leaf?
        bits = bits_of(node)
        if bits.get(position)
          position = bits.rank1(position)
          node = required_child(node.one)
        else
          position = bits.rank0(position)
          node = required_child(node.zero)
        end
      end
      node.low
    end

    def each
      return to_enum(:each) unless block_given?

      @length.times { |index| yield access(index) }
      self
    end

    def rank(value, position)
      unless position.is_a?(Integer) && position >= 0 && position <= @length
        raise IndexOutOfBoundsError, "Rank position out of range: #{position}"
      end

      root = @root
      return 0 if root.nil? || value < root.low || value > root.high

      node = root
      current_position = position
      until node.leaf?
        middle = node.low + ((node.high - node.low) / 2)
        bits = bits_of(node)
        if value <= middle
          current_position = bits.rank0(current_position)
          child = node.zero
        else
          current_position = bits.rank1(current_position)
          child = node.one
        end
        return 0 if child.nil?

        node = child
      end
      current_position
    end

    def range_count(*arguments)
      case arguments.length
      when 3
        value, left, right = arguments
        rank(value, right) - rank(value, left)
      when 4
        low_inclusive, high_inclusive, left, right = arguments
        if low_inclusive > high_inclusive
          raise InvalidArgumentError, "Range low must not exceed high."
        end

        validate_range(left, right)
        root = @root
        return 0 if root.nil? || high_inclusive.negative? || low_inclusive > @max_value

        count_less_or_equal(root, high_inclusive, left, right) -
          count_less_or_equal(root, low_inclusive - 1, left, right)
      else
        raise InvalidArgumentError, "Wavelet tree range_count expects 3 or 4 arguments."
      end
    end

    def quantile(left, right, k)
      validate_range(left, right)
      root = @root
      if root.nil? || k < 0 || k >= right - left
        raise InvalidArgumentError,
              "Quantile k out of range: #{k} Range size: #{right - left}"
      end

      node = root
      current_left = left
      current_right = right
      remaining = k
      until node.leaf?
        bits = bits_of(node)
        zero_left = bits.rank0(current_left)
        zero_right = bits.rank0(current_right)
        zero_count = zero_right - zero_left
        if remaining < zero_count
          current_left = zero_left
          current_right = zero_right
          node = required_child(node.zero)
        else
          remaining -= zero_count
          current_left = bits.rank1(current_left)
          current_right = bits.rank1(current_right)
          node = required_child(node.one)
        end
      end
      node.low
    end

    def inspect
      "#<DCP::WaveletTree size=#{@length} max_value=#{@max_value}>"
    end

    private

    def build(values, low, high)
      return Node.new(low, high, nil, nil, nil) if low == high

      middle = low + ((high - low) / 2)
      bits = Array.new(values.length)
      zeros = 0
      values.each_with_index do |value, index|
        one = value > middle
        bits[index] = one
        zeros += 1 unless one
      end
      zero_values = []
      one_values = []
      values.each do |value|
        if value > middle
          one_values << value
        else
          zero_values << value
        end
      end
      zero = zeros.zero? ? nil : build(zero_values, low, middle)
      one = one_values.empty? ? nil : build(one_values, middle + 1, high)
      Node.new(low, high, RankSelectBitVector.new(bits), zero, one)
    end

    def validate_range(left, right)
      return if left.is_a?(Integer) && right.is_a?(Integer) &&
                left >= 0 && right >= left && right <= @length

      raise IndexOutOfBoundsError,
            "Range out of bounds. Left: #{left} Right: #{right} Length: #{@length}"
    end

    def bits_of(node)
      bits = node.bits
      raise InvalidStateError, "Wavelet tree node is missing bits." if bits.nil?

      bits
    end

    def required_child(child)
      raise InvalidStateError, "Wavelet tree child is missing." if child.nil?

      child
    end

    def count_less_or_equal(node, value, left, right)
      return 0 if node.nil? || left >= right || value < node.low
      return right - left if node.high <= value
      return node.low <= value ? right - left : 0 if node.leaf?

      bits = bits_of(node)
      zero_left = bits.rank0(left)
      zero_right = bits.rank0(right)
      one_left = bits.rank1(left)
      one_right = bits.rank1(right)
      count_less_or_equal(node.zero, value, zero_left, zero_right) +
        count_less_or_equal(node.one, value, one_left, one_right)
    end
  end
end
