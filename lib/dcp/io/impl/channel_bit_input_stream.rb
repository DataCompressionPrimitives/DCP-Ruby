# frozen_string_literal: true

module DCP
  class ChannelBitInputStream < BitInputStream
    FIRST_BIT = 0x80
    LAST_BIT = 0x01
    READ_BUFFER_SIZE = 8192

    def initialize(io, buffer_size = READ_BUFFER_SIZE)
      super()
      @io = io
      @buffer_size = buffer_size
      @buffer = String.new(encoding: Encoding::BINARY)
      @buffer_position = 0
      @mask = FIRST_BIT
      @current = 0
    end

    def read_bit
      metrics.record_bit_read
      @current = read_channel_byte if @mask == FIRST_BIT
      result = (@current & @mask).zero? ? Bit::FALSE : Bit::TRUE
      @mask = @mask == LAST_BIT ? FIRST_BIT : (@mask >> 1)
      result
    end

    def read_byte
      if @mask == FIRST_BIT
        value = read_channel_byte
        metrics.record_byte_read
        return value
      end
      super
    end

    def read_bytes(count)
      raise InvalidArgumentError, "Negative byte count: #{count}" if count.negative?
      return super if @mask != FIRST_BIT

      chunks = []
      remaining = count
      while remaining.positive?
        fill_buffer if @buffer_position >= @buffer.bytesize
        chunk_length = [remaining, @buffer.bytesize - @buffer_position].min
        chunks << @buffer.byteslice(@buffer_position, chunk_length)
        @buffer_position += chunk_length
        metrics.record_bytes_read(chunk_length)
        remaining -= chunk_length
      end
      chunks.join
    end

    private

    def fill_buffer
      data = @io.read(@buffer_size)
      raise InvalidStateError, "Unable to read from ReadableByteChannel." if data.nil? || data.empty?

      @buffer = data.b
      @buffer_position = 0
    end

    def read_channel_byte
      fill_buffer if @buffer_position >= @buffer.bytesize
      value = @buffer.getbyte(@buffer_position)
      @buffer_position += 1
      value
    end
  end
end
