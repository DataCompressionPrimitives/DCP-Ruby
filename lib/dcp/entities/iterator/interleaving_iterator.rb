# frozen_string_literal: true

module DCP
  # Interleaves multiple iterables in round-robin chunks of a configurable size.
  class InterleavingIterator
    include Enumerable

    MISSING = Object.new.freeze
    private_constant :MISSING

    class Lookahead
      def initialize(source)
        @enumerator =
          if source.is_a?(Enumerator)
            source
          elsif source.respond_to?(:each)
            source.to_enum(:each)
          elsif source.respond_to?(:next)
            source
          else
            raise InvalidArgumentError, "Source must be iterable."
          end
        @buffered = MISSING
        @exhausted = false
      end

      def has_next?
        return true unless @buffered.equal?(MISSING)
        return false if @exhausted

        begin
          @buffered = @enumerator.next
          true
        rescue StopIteration
          @exhausted = true
          false
        end
      end

      def next_item
        raise StopIteration, "Source exhausted." unless has_next?

        value = @buffered
        @buffered = MISSING
        value
      end
    end
    private_constant :Lookahead

    attr_reader :chunk_size

    def initialize(chunk_size, *sources)
      unless chunk_size.is_a?(Integer) && chunk_size >= 1
        raise InvalidArgumentError, "Chunk size must be >= 1. ChunkSize: #{chunk_size}"
      end
      raise InvalidArgumentError, "Sources must not be null." if sources.nil?

      resolved_sources = resolve_sources(sources)
      resolved_sources.each do |source|
        raise InvalidArgumentError, "Source must not be null." if source.nil?
      end

      @chunk_size = chunk_size
      @iterators = resolved_sources.map { |source| Lookahead.new(source) }
      @current_source = -1
      @remaining_in_chunk = 0
    end

    def each
      return to_enum(:each) unless block_given?

      while advance_to_available?
        @remaining_in_chunk -= 1
        yield @iterators[@current_source].next_item
      end
      self
    end

    def has_next?
      advance_to_available?
    end

    def next_item
      unless advance_to_available?
        raise StopIteration, "Interleaving iterator exhausted."
      end

      @remaining_in_chunk -= 1
      @iterators[@current_source].next_item
    end
    alias next next_item

    private

    def resolve_sources(sources)
      if sources.length == 1 && nested_source_list?(sources[0])
        sources[0]
      else
        sources
      end
    end

    def nested_source_list?(candidate)
      return false unless candidate.is_a?(Array)
      return false if candidate.empty?

      candidate.all? do |element|
        element.respond_to?(:each) && !element.is_a?(String) && !element.is_a?(Symbol)
      end
    end

    def advance_to_available?
      return false if @iterators.empty?

      if @remaining_in_chunk.positive? && @iterators[@current_source].has_next?
        return true
      end

      @iterators.size.times do
        @current_source = (@current_source + 1) % @iterators.size
        next unless @iterators[@current_source].has_next?

        @remaining_in_chunk = @chunk_size
        return true
      end
      false
    end
  end
end
