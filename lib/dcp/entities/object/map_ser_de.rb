# frozen_string_literal: true

require_relative "../array/prototype_support"

module DCP
  # Insertion-ordered map whose keys and values serialize through prototypes.
  class MapSerDe
    include Enumerable

    MAXIMUM_COUNT = (1 << 31) - 1

    attr_reader :key_prototype, :value_prototype

    def initialize(key_prototype, value_prototype)
      raise InvalidArgumentError, "Key prototype must not be null." if key_prototype.nil?
      raise InvalidArgumentError, "Value prototype must not be null." if value_prototype.nil?

      @key_prototype = key_prototype
      @value_prototype = value_prototype
      @entries = {}
    end

    def self.read_from(bit_input_stream, key_prototype, value_prototype)
      count = UnsignedInteger.read_from(bit_input_stream, 32).value
      if count.negative? || count > MAXIMUM_COUNT
        raise InvalidArgumentError, "Map count out of range: #{count}"
      end

      decoded = new(key_prototype, value_prototype)
      count.times do
        key = PrototypeSupport.read_like(key_prototype, bit_input_stream)
        value = PrototypeSupport.read_like(value_prototype, bit_input_stream)
        decoded.put(key, value)
      end
      decoded
    end

    def put(key, value)
      raise InvalidArgumentError, "Map key and value must not be null." if key.nil? || value.nil?

      previous = @entries.key?(key) ? @entries[key] : nil
      @entries[key] = value
      previous
    end

    def get(key)
      @entries[key]
    end

    def [](key)
      @entries.fetch(key)
    end

    def []=(key, value)
      put(key, value)
    end

    def remove(key)
      @entries.delete(key)
    end
    alias delete remove

    def contains_key?(key)
      @entries.key?(key)
    end
    alias include? contains_key?
    alias key? contains_key?
    alias has_key? contains_key?

    def size
      @entries.size
    end
    alias length size

    def empty?
      @entries.empty?
    end

    def keys
      @entries.keys
    end

    def values
      @entries.values
    end

    def entries
      @entries.map { |key, value| [key, value] }
    end

    def to_h
      @entries.dup
    end

    def each
      return to_enum(:each) unless block_given?

      @entries.each { |key, value| yield key, value }
      self
    end

    def write_to(bit_output_stream)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      UnsignedInteger.new(@entries.size, 32).write_to(bit_output_stream)
      @entries.each do |key, value|
        key.write_to(bit_output_stream)
        value.write_to(bit_output_stream)
      end
      nil
    end

    def inspect
      "#<DCP::MapSerDe key=#{@key_prototype.inspect} value=#{@value_prototype.inspect} " \
        "entries=#{entries.inspect}>"
    end
  end
end
