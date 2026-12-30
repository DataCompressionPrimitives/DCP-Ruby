# frozen_string_literal: true

require_relative "rank_select_bit_vector"
require_relative "wavelet_tree"

module DCP
  # Stateless range-count, quantile and equality-filter query helpers over
  # wavelet trees, rank/select bit vectors and roaring bitmaps.
  module CompressedQuerySupport
    module_function

    def range_count(query, low_inclusive, high_inclusive, left = nil, right = nil)
      if query.is_a?(WaveletTree)
        if left.nil? || right.nil?
          raise InvalidArgumentError, "Wavelet tree range query requires left and right."
        end

        return query.range_count(low_inclusive, high_inclusive, left, right)
      end
      if query.nil?
        raise InvalidArgumentError, "Roaring bitmap must not be null." if left.nil? && right.nil?

        raise InvalidArgumentError, "Wavelet tree must not be null."
      end
      unless left.nil? && right.nil?
        raise InvalidArgumentError, "Wavelet tree must not be null."
      end

      if low_inclusive > high_inclusive
        raise InvalidArgumentError, "Range low must not exceed high."
      end

      values = bitmap_values(query)
      upper_bound(values, high_inclusive) - lower_bound(values, low_inclusive)
    end

    def quantile(query, first, second = nil, third = nil)
      if query.is_a?(WaveletTree)
        if second.nil? || third.nil?
          raise InvalidArgumentError, "Wavelet tree quantile requires left, right and k."
        end

        return query.quantile(first, second, third)
      end
      if query.nil?
        if second.nil? && third.nil?
          raise InvalidArgumentError, "Roaring bitmap must not be null."
        end

        raise InvalidArgumentError, "Wavelet tree must not be null."
      end
      unless second.nil? && third.nil?
        raise InvalidArgumentError, "Wavelet tree must not be null."
      end

      values = bitmap_values(query)
      if first < 0 || first >= values.length
        raise InvalidArgumentError,
              "Bitmap quantile out of range: #{first} Size: #{values.length}"
      end

      values[first]
    end

    def equality_count(tree, value, left, right)
      raise InvalidArgumentError, "Wavelet tree must not be null." if tree.nil?
      if left < 0 || right < left || right > tree.size
        raise IndexOutOfBoundsError, "Wavelet query range is out of bounds."
      end

      tree.range_count(value, left, right)
    end

    def equality_filter(query, value)
      if query.is_a?(WaveletTree)
        target = equality_value(value)
        equality_count(query, target, 0, query.size)
        positions = []
        query.size.times { |index| positions << index if query.access(index) == target }
        return positions
      end
      if query.is_a?(RankSelectBitVector)
        bit = bit_value(value)
        count = bit ? query.cardinality : query.length - query.cardinality
        positions = []
        (1..count).each do |occurrence|
          positions << (bit ? query.select1(occurrence) : query.select0(occurrence))
        end
        return positions
      end
      if query.nil?
        if value == true || value == false || value.is_a?(Bit)
          raise InvalidArgumentError, "Bit vector must not be null."
        end

        raise InvalidArgumentError, "Wavelet tree must not be null."
      end

      raise InvalidArgumentError, "Unsupported equality filter target."
    end

    def range_count_ones(vector, left, right)
      raise InvalidArgumentError, "Bit vector must not be null." if vector.nil?
      if left < 0 || right < left || right > vector.length
        raise IndexOutOfBoundsError, "Bit vector range is out of bounds."
      end

      vector.rank1(right) - vector.rank1(left)
    end

    def range_count_zeros(vector, left, right)
      raise InvalidArgumentError, "Bit vector must not be null." if vector.nil?
      if left < 0 || right < left || right > vector.length
        raise IndexOutOfBoundsError, "Bit vector range is out of bounds."
      end

      vector.rank0(right) - vector.rank0(left)
    end

    def contains(bitmap, value)
      raise InvalidArgumentError, "Roaring bitmap must not be null." if bitmap.nil?

      if bitmap.respond_to?(:contains)
        bitmap.contains(value)
      elsif bitmap.respond_to?(:contains?)
        bitmap.contains?(value)
      else
        raise InvalidArgumentError, "Roaring bitmap must define contains."
      end
    end

    def bitmap_values(bitmap)
      raw =
        if bitmap.respond_to?(:to_array)
          bitmap.to_array
        elsif bitmap.respond_to?(:to_list)
          bitmap.to_list
        elsif bitmap.respond_to?(:to_a)
          bitmap.to_a
        else
          raise InvalidArgumentError,
                "Roaring bitmap must provide to_list() or to_array()."
        end
      unless raw.is_a?(Array) || raw.respond_to?(:each)
        raise InvalidArgumentError, "Roaring bitmap values must be iterable."
      end

      values = []
      raw.each do |value|
        unless value.is_a?(Integer)
          raise InvalidArgumentError, "Roaring bitmap values must be integers."
        end

        values << value
      end
      values
    end

    def lower_bound(values, target)
      low = 0
      high = values.length
      while low < high
        middle = (low + high) >> 1
        if values[middle] < target
          low = middle + 1
        else
          high = middle
        end
      end
      low
    end

    def upper_bound(values, target)
      low = 0
      high = values.length
      while low < high
        middle = (low + high) >> 1
        if values[middle] <= target
          low = middle + 1
        else
          high = middle
        end
      end
      low
    end

    def equality_value(value)
      return value if value.is_a?(Integer)
      return value.to_i if value.is_a?(Bit)
      return 1 if value == true
      return 0 if value == false

      value.to_i
    end

    def bit_value(value)
      return value.true? if value.is_a?(Bit)
      return value if value == true || value == false
      return !value.zero? if value.is_a?(Integer)

      value ? true : false
    end

    private_class_method :bitmap_values, :lower_bound, :upper_bound,
                         :equality_value, :bit_value
  end
end
