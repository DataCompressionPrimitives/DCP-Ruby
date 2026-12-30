# frozen_string_literal: true

require_relative "prototype_support"
require_relative "sparse_array_support"

module DCP
  # Fixed-length sparse array storing only entries different from a default value.
  class SparseArray
    include Enumerable

    MAXIMUM_LENGTH = (1 << 31) - 1
    UNSET = Object.new.freeze
    private_constant :UNSET

    attr_reader :prototype, :length, :default_value

    def initialize(prototype, length = 0, default_value = UNSET)
      raise InvalidArgumentError, "Prototype must not be null." if prototype.nil?

      resolved_default = default_value.equal?(UNSET) ? prototype : default_value
      raise InvalidArgumentError, "Default must not be null." if resolved_default.nil?
      raise InvalidArgumentError, "Length must be an integer. Value: #{length.inspect}" unless length.is_a?(Integer)
      raise InvalidArgumentError, "Length cannot be negative: #{length}" if length.negative?
      raise InvalidArgumentError, "Length out of range: #{length}" if length > MAXIMUM_LENGTH

      @prototype = prototype
      @length = length
      @default_value = resolved_default
      @entries = {}
    end

    def self.read_from(bit_input_stream, prototype)
      decoded_length = UnsignedInteger.read_from(bit_input_stream, 32).value
      if decoded_length.negative? || decoded_length > MAXIMUM_LENGTH
        raise InvalidArgumentError, "Sparse array length out of range: #{decoded_length}"
      end

      decoded_default = PrototypeSupport.read_like(prototype, bit_input_stream)
      decoded_entries = SparseArraySupport.read_entries(bit_input_stream, prototype, decoded_length)
      decoded = new(prototype, decoded_length, decoded_default)
      decoded.send(:replace_entries, decoded_entries)
      decoded
    end

    def size
      @length
    end
    alias total_size size

    def empty?
      @length.zero?
    end

    def sparse_size
      @entries.size
    end

    def get(index)
      validate_index(index)
      @entries.fetch(index, @default_value)
    end

    def set(index, value)
      validate_index(index)
      raise InvalidArgumentError, "Value must not be null." if value.nil?

      if value == @default_value
        @entries.delete(index)
      else
        @entries[index] = value
      end
      value
    end

    def [](index)
      get(index)
    end

    def []=(index, value)
      set(index, value)
    end

    def include?(index)
      index.is_a?(Integer) && index >= 0 && index < @length
    end

    def keys
      @entries.keys.sort
    end

    def entries
      keys.each_with_object({}) { |index, sorted| sorted[index] = @entries[index] }
    end

    def each
      return to_enum(:each) unless block_given?

      @length.times { |index| yield get(index) }
      self
    end

    def write_to(bit_output_stream)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      UnsignedInteger.new(@length, 32).write_to(bit_output_stream)
      @default_value.write_to(bit_output_stream)
      SparseArraySupport.write_entries(bit_output_stream, @entries)
    end

    def inspect
      "#<DCP::SparseArray prototype=#{@prototype.inspect} length=#{@length} " \
        "default=#{@default_value.inspect} entries=#{entries.inspect}>"
    end

    private

    def validate_index(index)
      unless index.is_a?(Integer)
        raise InvalidArgumentError, "Index must be an integer. Value: #{index.inspect}"
      end
      return unless index.negative? || index >= @length

      raise IndexOutOfBoundsError, "Index out of range. Index: #{index} Length: #{@length}"
    end

    def replace_entries(entries)
      @entries = entries
    end
  end
end
