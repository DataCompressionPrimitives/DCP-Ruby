# frozen_string_literal: true

module DCP
  class RoaringBitmap
    include Enumerable

    ARRAY_CONTAINER_THRESHOLD = 4096
    MASK_32 = Constants::MASK_32
    MASK_64 = Constants::MASK_64
    SIGNED_MIN = -(1 << 31)
    SIGNED_MAX = (1 << 31) - 1
    UNSIGNED_MAX = MASK_32

    class ArrayContainer
      def initialize(values = nil)
        @values = values ? values.sort : []
      end

      def add(low_bits)
        position = @values.bsearch_index { |item| item >= low_bits } || @values.length
        if position < @values.length && @values[position] == low_bits
          return nil
        end

        @values.insert(position, low_bits)
        return BitmapContainer.from_lows(@values) if @values.length > ARRAY_CONTAINER_THRESHOLD

        nil
      end

      def remove(low_bits)
        position = @values.bsearch_index { |item| item >= low_bits } || @values.length
        @values.delete_at(position) if position < @values.length && @values[position] == low_bits
        self
      end

      def contains?(low_bits)
        position = @values.bsearch_index { |item| item >= low_bits } || @values.length
        position < @values.length && @values[position] == low_bits
      end

      def cardinality
        @values.length
      end

      def empty?
        @values.empty?
      end

      def to_lows
        @values.dup
      end

      def clone
        ArrayContainer.new(@values)
      end
    end

    class BitmapContainer
      attr_reader :words

      def initialize(words = nil, cardinality = 0)
        @words = words ? words.dup : Array.new(1024, 0)
        @cardinality = cardinality
      end

      def self.from_lows(lows)
        container = new
        lows.each { |low_bits| container.set_bit(low_bits) }
        container
      end

      def set_bit(low_bits)
        word_index = low_bits >> 6
        mask = 1 << (low_bits & 63)
        return if (@words[word_index] & mask) != 0

        @words[word_index] |= mask
        @cardinality += 1
      end

      def add(low_bits)
        set_bit(low_bits)
        nil
      end

      def remove(low_bits)
        word_index = low_bits >> 6
        mask = 1 << (low_bits & 63)
        return self if (@words[word_index] & mask).zero?

        @words[word_index] &= MASK_64 ^ mask
        @cardinality -= 1
        return ArrayContainer.new(to_lows) if @cardinality <= ARRAY_CONTAINER_THRESHOLD

        self
      end

      def contains?(low_bits)
        (@words[low_bits >> 6] & (1 << (low_bits & 63))) != 0
      end

      def cardinality
        @cardinality
      end

      def empty?
        @cardinality.zero?
      end

      def to_lows
        result = []
        1024.times do |word_index|
          word = @words[word_index]
          while word != 0
            lowest = word & -word
            bit = lowest.bit_length - 1
            result << ((word_index << 6) + bit)
            word &= word - 1
          end
        end
        result
      end

      def clone
        BitmapContainer.new(@words, @cardinality)
      end
    end

    def initialize(values = nil)
      @containers = {}
      values&.each { |value| add(value) }
    end

    def self.from_values(values)
      new(values)
    end

    def initialize_copy(other)
      super
      @containers = @containers.each_with_object({}) do |(key, container), copy|
        copy[key] = container.clone
      end
    end

    def add(value)
      high_bits, low_bits = split_value(value)
      add_raw((high_bits << 16) | low_bits)
      self
    end

    def remove(value)
      high_bits, low_bits = split_value(value)
      remove_raw((high_bits << 16) | low_bits)
    end

    def discard(value)
      remove(value)
      self
    end

    def contains?(value)
      high_bits, low_bits = split_value(value)
      contains_raw((high_bits << 16) | low_bits)
    end

    def include?(value)
      return false unless value.is_a?(Integer)

      contains?(value)
    end
    alias member? include?

    def cardinality
      @containers.values.sum(&:cardinality)
    end
    alias size cardinality
    alias length cardinality

    def empty?
      @containers.empty?
    end
    alias is_empty? empty?

    def clear
      @containers.clear
      self
    end

    def to_a
      raw_values.map { |raw_value| signed_int32(raw_value) }
    end
    alias to_list to_a
    alias to_array to_a

    def each
      return to_enum(:each) unless block_given?

      to_a.each { |value| yield value }
      self
    end

    def copy
      dup
    end

    def or(other)
      other_bitmap = require_other(other)
      other_bitmap.raw_values.each { |raw_value| add_raw(raw_value) }
      self
    end
    alias or! or
    alias or_ or
    alias union! or
    alias merge! or

    def and(other)
      other_bitmap = require_other(other)
      replacements = {}
      @containers.each do |high_bits, container|
        intersection = container.to_lows.select do |low_bits|
          other_bitmap.contains_raw((high_bits << 16) | low_bits)
        end
        if intersection.empty?
          replacements[high_bits] = nil
        elsif intersection.length > ARRAY_CONTAINER_THRESHOLD
          replacements[high_bits] = BitmapContainer.from_lows(intersection)
        else
          replacements[high_bits] = ArrayContainer.new(intersection)
        end
      end
      replacements.each do |high_bits, replacement|
        if replacement.nil?
          @containers.delete(high_bits)
        else
          @containers[high_bits] = replacement
        end
      end
      self
    end
    alias and! and
    alias and_ and
    alias intersection! and

    def xor(other)
      other_bitmap = require_other(other)
      other_bitmap.raw_values.each do |raw_value|
        if contains_raw(raw_value)
          remove_raw(raw_value)
        else
          add_raw(raw_value)
        end
      end
      self
    end
    alias xor! xor
    alias symmetric_difference! xor

    def update(*others)
      others.each { |other| self.or(other) }
      self
    end

    def intersection_update(*others)
      others.each { |other| self.and(other) }
      self
    end

    def symmetric_difference_update(other)
      xor(other)
      self
    end

    def union(*others)
      result = copy
      others.each { |other| result.or(other) }
      result
    end

    def intersection(*others)
      result = copy
      others.each { |other| result.and(other) }
      result
    end

    def difference(*others)
      result = copy
      others.each do |other|
        other_bitmap = require_other(other)
        other_bitmap.raw_values.each { |raw_value| result.remove_raw(raw_value) }
      end
      result
    end

    def symmetric_difference(other)
      result = copy
      result.xor(other)
      result
    end

    def |(other)
      union(other)
    end

    def &(other)
      intersection(other)
    end

    def ^(other)
      symmetric_difference(other)
    end

    def -(other)
      difference(other)
    end

    def ==(other)
      other.is_a?(RoaringBitmap) && raw_values == other.raw_values
    end
    alias eql? ==

    def hash
      raw_values.hash
    end

    def inspect
      "#<DCP::RoaringBitmap #{to_a.inspect}>"
    end

    def write_to(bit_output_stream)
      BitStreamCodecSupport.write_unsigned(
        bit_output_stream, @containers.length, Constants::BITS_IN_AN_INT
      )
      @containers.keys.sort.each do |high_bits|
        container = @containers[high_bits]
        BitStreamCodecSupport.write_unsigned(
          bit_output_stream, high_bits, Constants::BITS_IN_A_SHORT
        )
        if container.is_a?(BitmapContainer)
          bit_output_stream.write_bit(Bit::TRUE)
          BitStreamCodecSupport.write_unsigned(
            bit_output_stream, container.cardinality, Constants::BITS_IN_AN_INT
          )
          container.words.each do |word|
            BitStreamCodecSupport.write_unsigned(
              bit_output_stream, word & MASK_64, Constants::BITS_IN_A_LONG
            )
          end
        else
          bit_output_stream.write_bit(Bit::FALSE)
          values = container.to_lows
          BitStreamCodecSupport.write_unsigned(
            bit_output_stream, values.length, Constants::BITS_IN_AN_INT
          )
          values.each do |low_bits|
            BitStreamCodecSupport.write_unsigned(
              bit_output_stream, low_bits, Constants::BITS_IN_A_SHORT
            )
          end
        end
      end
      nil
    end

    def self.read_from(bit_input_stream)
      if bit_input_stream.nil?
        raise InvalidArgumentError, "BitInputStream must not be null."
      end

      begin
        container_count = BitStreamCodecSupport.read_unsigned(
          bit_input_stream, Constants::BITS_IN_AN_INT
        )
        if container_count > 65_536
          raise InvalidArgumentError,
                "Container count out of range. Count: #{container_count}"
        end

        bitmap = new
        container_count.times do
          key = BitStreamCodecSupport.read_unsigned(
            bit_input_stream, Constants::BITS_IN_A_SHORT
          )
          is_bitmap = bit_input_stream.read_bit.true?
          if is_bitmap
            read_bitmap_container(bit_input_stream, bitmap, key)
          else
            read_array_container(bit_input_stream, bitmap, key)
          end
        end
        bitmap
      rescue InvalidStateError, IndexOutOfBoundsError
        raise InvalidArgumentError, "Encoded Roaring bitmap truncated."
      end
    end

    def self.read_bitmap_container(bit_input_stream, bitmap, key)
      cardinality = BitStreamCodecSupport.read_unsigned(
        bit_input_stream, Constants::BITS_IN_AN_INT
      )
      if cardinality > 65_536
        raise InvalidArgumentError,
              "Bitmap container cardinality out of range. #{cardinality}"
      end

      words = Array.new(1024) do
        BitStreamCodecSupport.read_fixed_width(
          bit_input_stream, Constants::BITS_IN_A_LONG
        ) & MASK_64
      end
      bitmap.send(:set_container, key, BitmapContainer.new(words, cardinality)) if cardinality.positive?
    end
    private_class_method :read_bitmap_container

    def self.read_array_container(bit_input_stream, bitmap, key)
      cardinality = BitStreamCodecSupport.read_unsigned(
        bit_input_stream, Constants::BITS_IN_AN_INT
      )
      if cardinality > ARRAY_CONTAINER_THRESHOLD
        raise InvalidArgumentError,
              "Array container cardinality out of range. #{cardinality}"
      end

      container = ArrayContainer.new
      cardinality.times do
        value = BitStreamCodecSupport.read_unsigned(
          bit_input_stream, Constants::BITS_IN_A_SHORT
        )
        updated = container.add(value)
        container = updated unless updated.nil?
      end
      bitmap.send(:set_container, key, container) unless container.empty?
    end
    private_class_method :read_array_container

    def read_from(bit_input_stream)
      self.class.read_from(bit_input_stream)
    end

    protected

    def split_value(value)
      unless value.is_a?(Integer)
        raise InvalidArgumentError, "Roaring bitmap value must be an Integer."
      end
      if value < SIGNED_MIN || value > UNSIGNED_MAX
        raise InvalidArgumentError, "Roaring bitmap value out of 32-bit range: #{value}"
      end

      raw = value & MASK_32
      [raw >> 16, raw & 0xFFFF]
    end

    def set_container(high_bits, container)
      @containers[high_bits] = container
    end

    def add_raw(raw_value)
      high_bits = raw_value >> 16
      low_bits = raw_value & 0xFFFF
      container = @containers[high_bits]
      if container.nil?
        created = ArrayContainer.new
        created.add(low_bits)
        @containers[high_bits] = created
        return
      end
      updated = container.add(low_bits)
      @containers[high_bits] = updated unless updated.nil?
    end

    def remove_raw(raw_value)
      high_bits = raw_value >> 16
      low_bits = raw_value & 0xFFFF
      container = @containers[high_bits]
      return false if container.nil? || !container.contains?(low_bits)

      updated = container.remove(low_bits)
      if updated.empty?
        @containers.delete(high_bits)
      elsif !updated.equal?(container)
        @containers[high_bits] = updated
      end
      true
    end

    def contains_raw(raw_value)
      high_bits = raw_value >> 16
      low_bits = raw_value & 0xFFFF
      container = @containers[high_bits]
      !container.nil? && container.contains?(low_bits)
    end

    def raw_values
      result = []
      @containers.keys.sort.each do |high_bits|
        @containers[high_bits].to_lows.each do |low_bits|
          result << ((high_bits << 16) | low_bits)
        end
      end
      result
    end

    def signed_int32(value)
      masked = value & MASK_32
      masked >= (1 << 31) ? masked - (1 << 32) : masked
    end

    def require_other(other)
      unless other.is_a?(RoaringBitmap)
        raise InvalidArgumentError, "Other bitmap must not be null."
      end

      other
    end
  end
end
