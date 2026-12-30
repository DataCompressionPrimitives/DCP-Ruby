# frozen_string_literal: true

module DCP
  class ByteArrayBitInputStream < BitInputStream
    FIRST_BIT = 0x80
    LAST_BIT = 0x01

    attr_reader :position

    def initialize(data, offset = 0, length = nil)
      super()
      raise InvalidArgumentError, "Data must not be nil." if data.nil?
      raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)

      @data = data.dup.force_encoding(Encoding::BINARY)
      length = @data.bytesize - offset if length.nil?
      if offset.negative? || length.negative? || offset + length > @data.bytesize
        raise IndexOutOfBoundsError, "Invalid data range."
      end

      @position = offset
      @end = offset + length
      @mask = FIRST_BIT
      @current = 0
    end

    def read_bit
      metrics.record_bit_read
      if @mask == FIRST_BIT
        raise InvalidStateError, "No more bytes to read." if @position >= @end

        @current = @data.getbyte(@position)
        @position += 1
      end
      result = (@current & @mask).zero? ? Bit::FALSE : Bit::TRUE
      @mask = @mask == LAST_BIT ? FIRST_BIT : (@mask >> 1)
      result
    end

    def read_byte
      if @mask == FIRST_BIT
        raise InvalidStateError, "No more bytes to read." if @position >= @end

        value = @data.getbyte(@position)
        @position += 1
        metrics.record_byte_read
        return value
      end
      super
    end

    def read_bytes(count)
      raise InvalidArgumentError, "Negative byte count: #{count}" if count.negative?

      if @mask != FIRST_BIT
        return super
      end
      raise InvalidStateError, "No more bytes to read." if @position + count > @end

      value = @data.byteslice(@position, count)
      @position += count
      metrics.record_bytes_read(count)
      value
    end

    def available
      [@end - @position, 0].max
    end
  end
end
