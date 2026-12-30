# frozen_string_literal: true

module DCP
  # Iterator over signed integers in ZigZag order: 0, -1, 1, -2, 2, -3, 3, ...
  class ZigZagIterator
    include Enumerable

    LONG_MAX = (1 << 63) - 1

    attr_reader :limit

    def initialize(limit = LONG_MAX)
      unless limit.is_a?(Integer) && limit >= 0
        raise InvalidArgumentError, "Limit cannot be negative. Limit: #{limit}"
      end

      @limit = limit
      @index = 0
    end

    def each
      return to_enum(:each) unless block_given?

      while @index < @limit
        encoded = @index
        @index += 1
        yield ZigZagUtil.zigzag_decode(encoded)
      end
      self
    end

    def has_next?
      @index < @limit
    end

    def next_item
      raise StopIteration, "ZigZag iterator exhausted." unless has_next?

      encoded = @index
      @index += 1
      ZigZagUtil.zigzag_decode(encoded)
    end
    alias next next_item
  end
end
