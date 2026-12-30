# frozen_string_literal: true

require_relative "../../errors"
require_relative "rolling_hash"

module DCP
  module ContentDefinedChunker
    class Chunk
      attr_reader :offset, :length

      def initialize(offset, length)
        @offset = offset
        @length = length
        freeze
      end

      def ==(other)
        other.is_a?(Chunk) && @offset == other.offset && @length == other.length
      end
      alias eql? ==

      def hash
        [@offset, @length].hash
      end

      def inspect
        "#<DCP::ContentDefinedChunker::Chunk offset=#{@offset} length=#{@length}>"
      end
    end

    module_function

    def chunk(data, minimum_chunk_size, maximum_chunk_size, average_chunk_size, base)
      raise InvalidArgumentError, "Data must not be null." if data.nil?
      if minimum_chunk_size < 1 || maximum_chunk_size < minimum_chunk_size
        raise InvalidArgumentError, "Invalid content-defined chunk bounds."
      end
      if average_chunk_size < 1 || (average_chunk_size & (average_chunk_size - 1)) != 0
        raise InvalidArgumentError, "Average chunk size must be a power of two."
      end

      mask = average_chunk_size - 1
      window_size = [32, minimum_chunk_size].min
      chunks = []
      start = 0
      while start < data.bytesize
        limit = [data.bytesize, start + maximum_chunk_size].min
        rolling = RollingHash.new(window_size, base)
        end_position = limit
        position = start
        while position < limit
          if (position - start) < window_size
            rolling.append(data.getbyte(position))
          else
            rolling.slide(data.getbyte(position - window_size), data.getbyte(position))
          end
          length = position - start + 1
          if length >= minimum_chunk_size && (((rolling.value & mask) == 0) || length == maximum_chunk_size)
            end_position = position + 1
            break
          end
          position += 1
        end
        chunks << Chunk.new(start, end_position - start)
        start = end_position
      end
      chunks
    end
  end
end
