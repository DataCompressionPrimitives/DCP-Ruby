# frozen_string_literal: true

require_relative "prototype_support"

module DCP
  # Fixed-sequence array of serializable values sharing one prototype.
  #
  # Ruby's core +Array+ cannot be reopened as a DCP value type, so the Java/Python
  # +Array+ container is exposed as +ArrayPrimitive+ (also aliased as +ValuesArray+).
  class ArrayPrimitive
    include Enumerable

    MAXIMUM_COUNT = (1 << 31) - 1

    attr_reader :prototype

    def initialize(prototype, values = nil, *extra_values)
      raise InvalidArgumentError, "Prototype must not be null." if prototype.nil?

      values = [values, *extra_values] unless extra_values.empty?
      @prototype = prototype
      @values = []
      values.each { |value| append(value) } unless values.nil?
    end

    def self.read_from(bit_input_stream, prototype)
      count = UnsignedInteger.read_from(bit_input_stream, 32).value
      if count.negative? || count > MAXIMUM_COUNT
        raise InvalidArgumentError, "Array count out of range: #{count}"
      end

      values = Array.new(count) { PrototypeSupport.read_like(prototype, bit_input_stream) }
      new(prototype, values)
    end

    def size
      @values.size
    end
    alias length size

    def empty?
      @values.empty?
    end

    def values
      @values.dup
    end

    def each
      return to_enum(:each) unless block_given?

      @values.each { |value| yield value }
      self
    end

    def [](index)
      return @values[index] if index.is_a?(Range)

      unless index.is_a?(Integer)
        raise InvalidArgumentError, "Index must be an integer or range. Value: #{index.inspect}"
      end

      if index.negative? || index >= @values.size
        raise IndexOutOfBoundsError,
              "Array index out of range: #{index} Size: #{@values.size}"
      end
      @values[index]
    end
    alias get []

    def append(value)
      raise InvalidArgumentError, "Value must not be null." if value.nil?

      @values << value
      self
    end
    alias add append

    def include?(value)
      @values.include?(value)
    end

    def write_to(bit_output_stream)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      UnsignedInteger.new(@values.size, 32).write_to(bit_output_stream)
      @values.each { |value| value.write_to(bit_output_stream) }
      nil
    end

    def ==(other)
      other.is_a?(ArrayPrimitive) && @prototype == other.prototype && @values == other.values
    end
    alias eql? ==

    def hash
      [@prototype, @values].hash
    end

    def inspect
      "#<DCP::ArrayPrimitive prototype=#{@prototype.inspect} values=#{@values.inspect}>"
    end
  end

  ValuesArray = ArrayPrimitive
end
