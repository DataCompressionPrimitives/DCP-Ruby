# frozen_string_literal: true

require_relative "sparse_array_support"

module DCP
  # Sparse mapping from non-negative integer indices to serializable values.
  class IndexedArray
    include Enumerable

    MAXIMUM_INDEX_EXCLUSIVE = 1 << 31

    attr_reader :prototype

    def initialize(prototype)
      raise InvalidArgumentError, "Prototype must not be null." if prototype.nil?

      @prototype = prototype
      @entries = {}
    end

    def self.read_from(bit_input_stream, prototype)
      decoded = new(prototype)
      entries = SparseArraySupport.read_entries(
        bit_input_stream, prototype, MAXIMUM_INDEX_EXCLUSIVE
      )
      decoded.send(:replace_entries, entries)
      decoded
    end

    def put(index, value)
      validate_index(index)
      raise InvalidArgumentError, "Value must not be null." if value.nil?

      @entries[index] = value
    end

    def get(index, default = nil)
      @entries.fetch(index, default)
    end

    def [](index)
      if @entries.key?(index)
        @entries[index]
      else
        raise KeyError, "Key not found: #{index.inspect}"
      end
    end

    def []=(index, value)
      put(index, value)
    end

    def remove(index)
      @entries.delete(index)
    end
    alias delete remove

    def contains_index?(index)
      @entries.key?(index)
    end
    alias include? contains_index?
    alias key? contains_index?
    alias has_key? contains_index?

    def size
      @entries.size
    end
    alias length size

    def empty?
      @entries.empty?
    end

    def keys
      @entries.keys.sort
    end

    def entries
      keys.each_with_object({}) { |index, sorted| sorted[index] = @entries[index] }
    end

    def values
      keys.map { |index| @entries[index] }
    end

    def each
      return to_enum(:each) unless block_given?

      keys.each { |index| yield index, @entries[index] }
      self
    end

    def write_to(bit_output_stream)
      SparseArraySupport.write_entries(bit_output_stream, @entries)
    end

    def inspect
      "#<DCP::IndexedArray prototype=#{@prototype.inspect} entries=#{entries.inspect}>"
    end

    private

    def validate_index(index)
      raise InvalidArgumentError, "Index must be an integer. Value: #{index.inspect}" unless index.is_a?(Integer)
      raise InvalidArgumentError, "Index cannot be negative: #{index}" if index.negative?
      raise InvalidArgumentError, "Index out of range: #{index}" if index >= MAXIMUM_INDEX_EXCLUSIVE
    end

    def replace_entries(entries)
      @entries = entries
    end
  end
end
