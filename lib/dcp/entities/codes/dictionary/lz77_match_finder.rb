# frozen_string_literal: true

module DCP
  class Lz77MatchFinder
    HASH_BITS = 16
    HASH_SIZE = 1 << HASH_BITS
    HASH_MULTIPLIER = 0x1E35A7BD
    MASK_32 = Constants::MASK_32

    class Match
      attr_reader :length, :distance

      def initialize(length = 0, distance = 0)
        @length = length
        @distance = distance
      end

      NONE = new(0, 0).freeze

      def found?
        @length.positive?
      end
      alias is_found? found?

      def ==(other)
        other.is_a?(Match) && @length == other.length && @distance == other.distance
      end
      alias eql? ==

      def hash
        [@length, @distance].hash
      end

      def to_a
        [@length, @distance]
      end

      def inspect
        "#<DCP::Lz77MatchFinder::Match length=#{@length} distance=#{@distance}>"
      end
    end

    def initialize(input, window_size, minimum_match, maximum_match, chain_limit = 64)
      raise InvalidArgumentError, "Input must not be null." if input.nil?
      unless input.is_a?(String)
        raise InvalidArgumentError, "Input must be a String."
      end
      if window_size < 1 || minimum_match < 1 ||
         maximum_match < minimum_match || chain_limit < 1
        raise InvalidArgumentError, "Invalid LZ77 match finder parameters."
      end

      @input = input.b
      @window_size = window_size
      @minimum_match = minimum_match
      @maximum_match = maximum_match
      @chain_limit = chain_limit
      @head = Array.new(HASH_SIZE, -1)
      @previous = Array.new(@input.bytesize, -1)
    end

    def find_longest_match(position)
      validate_position(position)
      return Match::NONE if position + 3 > @input.bytesize

      maximum_length = [@maximum_match, @input.bytesize - position].min
      best_length = 0
      best_distance = 0
      candidate = @head[hash_at(position)]
      chain = 0
      while candidate >= 0 && chain < @chain_limit
        if candidate < position && position - candidate <= @window_size
          if @input.getbyte(candidate + best_length) ==
             @input.getbyte(position + best_length)
            length = 0
            while length < maximum_length &&
                  @input.getbyte(candidate + length) ==
                  @input.getbyte(position + length)
              length += 1
            end
            if length > best_length
              best_length = length
              best_distance = position - candidate
              break if length == maximum_length
            end
          end
        end
        candidate = @previous[candidate]
        chain += 1
      end
      return Match::NONE if best_length < @minimum_match

      Match.new(best_length, best_distance)
    end

    def insert(position)
      validate_position(position)
      return if position + 3 > @input.bytesize

      hash_value = hash_at(position)
      @previous[position] = @head[hash_value]
      @head[hash_value] = position
      nil
    end

    private

    def validate_position(position)
      if position.negative? || position >= @input.bytesize
        raise InvalidArgumentError, "Position out of range: #{position}"
      end
    end

    def hash_at(position)
      value = (@input.getbyte(position) << 16) |
              (@input.getbyte(position + 1) << 8) |
              @input.getbyte(position + 2)
      ((value * HASH_MULTIPLIER) & MASK_32) >> (32 - HASH_BITS)
    end
  end
end
