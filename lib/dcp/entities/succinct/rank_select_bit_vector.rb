# frozen_string_literal: true

module DCP
  # Bit vector supporting rank (prefix counts) and select (occurrence positions).
  class RankSelectBitVector
    include Enumerable

    def initialize(bits)
      raise InvalidArgumentError, "Bits must not be null." if bits.nil?
      unless bits.respond_to?(:each)
        raise InvalidArgumentError, "Bits must be iterable."
      end

      values = []
      bits.each { |bit| values << bit_true?(bit) }
      @length = values.length
      word_count = (@length + 63) >> 6
      @words = Array.new(word_count, 0)
      values.each_with_index do |value, index|
        @words[index >> 6] |= 1 << (index & 63) if value
      end
      @word_ranks = Array.new(word_count + 1, 0)
      word_count.times do |word_index|
        @word_ranks[word_index + 1] =
          @word_ranks[word_index] + popcount(@words[word_index])
      end
    end

    def length
      @length
    end
    alias size length

    def empty?
      @length.zero?
    end

    def cardinality
      @word_ranks[@words.length]
    end
    alias count_ones cardinality

    def [](index)
      if index.is_a?(Range)
        return index.to_a.map { |item| self[item] }
      end
      validate_index(index)
      ((@words[index >> 6] >> (index & 63)) & 1) != 0
    end

    def get(index)
      self[index]
    end

    def each
      return to_enum(:each) unless block_given?

      @length.times do |index|
        word = @words[index >> 6]
        yield(((word >> (index & 63)) & 1) != 0)
      end
      self
    end

    def rank1(position)
      validate_position(position)
      return 0 if position.zero?

      word_index = (position - 1) >> 6
      used = position - (word_index << 6)
      mask = used == 64 ? Constants::MASK_64 : (1 << used) - 1
      @word_ranks[word_index] + popcount(@words[word_index] & mask)
    end

    def rank0(position)
      position - rank1(position)
    end

    def rank(bit, position)
      bit_true?(bit) ? rank1(position) : rank0(position)
    end

    def select1(occurrence)
      select(true, occurrence)
    end

    def select0(occurrence)
      select(false, occurrence)
    end

    def select(bit, occurrence)
      one = bit_true?(bit)
      total = one ? rank1(@length) : rank0(@length)
      if occurrence < 1 || occurrence > total
        raise InvalidArgumentError,
              "Select occurrence out of range: #{occurrence} Total: #{total}"
      end

      low = 0
      high = @words.length - 1
      while low < high
        middle = (low + high) >> 1
        if count_up_to_word(one, middle) >= occurrence
          high = middle
        else
          low = middle + 1
        end
      end

      word_index = low
      remaining = occurrence - count_up_to_word(one, word_index - 1)
      word = one ? @words[word_index] : ((~@words[word_index]) & Constants::MASK_64)
      if !one && word_index == @words.length - 1 && (@length & 63) != 0
        word &= (1 << (@length & 63)) - 1
      end
      (remaining - 1).times { word &= word - 1 }
      trailing_zeros = (word & -word).bit_length - 1
      (word_index << 6) + trailing_zeros
    end

    def to_s
      each.map { |bit| bit ? "1" : "0" }.join
    end

    def ==(other)
      other.is_a?(RankSelectBitVector) &&
        @length == other.length &&
        @words == other.instance_variable_get(:@words)
    end
    alias eql? ==

    def hash
      [@length, @words].hash
    end

    def inspect
      "#<DCP::RankSelectBitVector bits=#{to_s.inspect} cardinality=#{cardinality}>"
    end

    private

    def bit_true?(value)
      if value.is_a?(Bit)
        value.true?
      elsif value == true || value == false
        value
      elsif value.is_a?(Integer)
        !value.zero?
      elsif value.respond_to?(:true?)
        value.true?
      else
        value ? true : false
      end
    end

    def popcount(value)
      count = 0
      current = value
      while current != 0
        current &= current - 1
        count += 1
      end
      count
    end

    def count_up_to_word(one, word_index)
      return 0 if word_index.negative?

      ones = @word_ranks[word_index + 1]
      bits = [@length, (word_index + 1) << 6].min
      one ? ones : bits - ones
    end

    def validate_index(index)
      unless index.is_a?(Integer)
        raise InvalidArgumentError, "Index must be an integer. Value: #{index.inspect}"
      end
      return if index >= 0 && index < @length

      raise IndexOutOfBoundsError, "Index out of range: #{index}"
    end

    def validate_position(position)
      unless position.is_a?(Integer)
        raise InvalidArgumentError, "Position must be an integer. Value: #{position.inspect}"
      end
      return if position >= 0 && position <= @length

      raise IndexOutOfBoundsError, "Position out of range: #{position}"
    end
  end
end
