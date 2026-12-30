# frozen_string_literal: true

module DCP
  class ChannelBitOutputStream < BitOutputStream
    FIRST_BIT = 0x80
    LAST_BIT = 0x01
    WRITE_BUFFER_SIZE = 8192

    def initialize(io, buffer_size = WRITE_BUFFER_SIZE)
      super()
      @io = io
      @buffer_size = buffer_size
      @buffer = String.new(encoding: Encoding::BINARY)
      @mask = FIRST_BIT
      @current = 0
    end

    def write_bit(bit)
      metrics.record_bit_write
      @current |= @mask if Bit.from_bool(bit).true?
      if @mask == LAST_BIT
        write_channel_byte(@current)
        @mask = FIRST_BIT
        @current = 0
      else
        @mask >>= 1
      end
      nil
    end

    def write_byte(value)
      if @mask == FIRST_BIT
        write_channel_byte(value & 0xFF)
        metrics.record_byte_write
        return nil
      end
      super
    end

    def write_bytes(data)
      raise InvalidArgumentError, "Data must not be nil." if data.nil?
      raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)

      return super(data) if @mask != FIRST_BIT

      raw = data.b
      offset = 0
      remaining = raw.bytesize
      while remaining.positive?
        flush_buffer if @buffer.bytesize >= @buffer_size
        chunk_length = [remaining, @buffer_size - @buffer.bytesize].min
        @buffer << raw.byteslice(offset, chunk_length)
        metrics.record_bytes_written(chunk_length)
        offset += chunk_length
        remaining -= chunk_length
      end
      nil
    end

    def write_bits(bits)
      bits.each { |bit| write_bit(bit) }
      nil
    end

    def flush_bits
      if @mask != FIRST_BIT
        write_channel_byte(@current)
        @mask = FIRST_BIT
        @current = 0
      end
      flush_buffer
      metrics.record_flush
      nil
    end

    private

    def flush_buffer
      return if @buffer.empty?

      @io.write(@buffer)
      @buffer = String.new(encoding: Encoding::BINARY)
    end

    def write_channel_byte(value)
      flush_buffer if @buffer.bytesize >= @buffer_size
      @buffer << value
    end
  end
end
