# frozen_string_literal: true

module DCP
  # Strided permutation ("slurm") iterator over the index range [0, size).
  class SlurmIterator
    include Enumerable

    attr_reader :size, :stride

    def initialize(size, stride = nil)
      raise InvalidArgumentError, "Size cannot be negative. Size: #{size}" unless size.is_a?(Integer) && size >= 0

      resolved_stride = stride.nil? ? default_stride(size) : stride
      if size.positive? && (resolved_stride < 1 || size.gcd(resolved_stride) != 1)
        raise InvalidArgumentError,
              "Stride must be positive and coprime to size. Size: #{size} Stride: #{resolved_stride}"
      end

      @size = size
      @stride = resolved_stride
      @count = 0
      @current = 0
    end

    def each
      return to_enum(:each) unless block_given?

      while @count < @size
        value = @current
        @current = (@current + @stride) % @size
        @count += 1
        yield value
      end
      self
    end

    def has_next?
      @count < @size
    end

    def next_item
      raise StopIteration, "Slurm iterator exhausted." unless has_next?

      value = @current
      @current = (@current + @stride) % @size
      @count += 1
      value
    end
    alias next next_item

    private

    def default_stride(limit)
      return 1 if limit <= 1

      candidate = [1, limit / 2].max
      candidate += 1 while limit.gcd(candidate) != 1
      candidate
    end
  end
end
