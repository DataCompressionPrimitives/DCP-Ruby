# frozen_string_literal: true

module DCP
  class ByteArrayBitOutputStream < BitOutputStream
    FIRST_BIT = 0x80
    LAST_BIT = 0x01
    INITIAL_CAPACITY = 256

    def initialize(capacity = INITIAL_CAPACITY)
      super()
      @buffer = String.new(capacity: capacity, encoding: Encoding::BINARY)
      @mask = FIRST_BIT
      @current = 0
    end

    def write_bit(bit)
      metrics.record_bit_write
      @current |= @mask if Bit.from_bool(bit).true?
      if @mask == LAST_BIT
        @buffer << @current
        @mask = FIRST_BIT
        @current = 0
      else
        @mask >>= 1
      end
      nil
    end

    def write_byte(value)
      if @mask == FIRST_BIT
        @buffer << (value & 0xFF)
        metrics.record_byte_write
        return nil
      end
      super
    end

    def write_bytes(data)
      raise InvalidArgumentError, "Data must not be nil." if data.nil?
      raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)

      if @mask != FIRST_BIT
        return super(data)
      end

      raw = data.b
      @buffer << raw
      metrics.record_bytes_written(raw.bytesize)
      nil
    end

    def write_bits(bits)
      bits.each { |bit| write_bit(bit) }
      nil
    end

    def flush_bits
      if @mask != FIRST_BIT
        @buffer << @current
        @mask = FIRST_BIT
        @current = 0
      end
      metrics.record_flush
      nil
    end

    def size
      @buffer.bytesize
    end
    alias bytesize size

    def to_bytes
      flush_bits if @mask != FIRST_BIT
      @buffer.dup
    end
    alias getvalue to_bytes

    def to_s
      @buffer
    end
  end
end
