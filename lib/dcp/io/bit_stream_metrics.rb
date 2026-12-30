# frozen_string_literal: true

module DCP
  class BitStreamMetrics
    attr_accessor :bits_read, :bits_written, :bytes_read, :bytes_written, :flushes

    def initialize
      @bits_read = 0
      @bits_written = 0
      @bytes_read = 0
      @bytes_written = 0
      @flushes = 0
    end

    def record_bit_read
      @bits_read += 1
    end

    def record_bits_read(count)
      @bits_read += count
    end

    def record_byte_read
      @bytes_read += 1
      @bits_read += 8
    end

    def record_bytes_read(count)
      @bytes_read += count
      @bits_read += count * 8
    end

    def record_bit_write
      @bits_written += 1
    end

    def record_bits_written(count)
      @bits_written += count
    end

    def record_byte_write
      @bytes_written += 1
      @bits_written += 8
    end

    def record_bytes_written(count)
      @bytes_written += count
      @bits_written += count * 8
    end

    def record_flush
      @flushes += 1
    end

    def reset
      @bits_read = 0
      @bits_written = 0
      @bytes_read = 0
      @bytes_written = 0
      @flushes = 0
      self
    end

    def ==(other)
      other.is_a?(BitStreamMetrics) &&
        [bits_read, bits_written, bytes_read, bytes_written, flushes] ==
          [other.bits_read, other.bits_written, other.bytes_read, other.bytes_written, other.flushes]
    end

    def to_s
      "bitsRead=#{@bits_read} bitsWritten=#{@bits_written} bytesRead=#{@bytes_read} " \
        "bytesWritten=#{@bytes_written} flushes=#{@flushes}"
    end
  end
end
