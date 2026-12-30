# frozen_string_literal: true

module DCP
  class BitOutputStream
    attr_reader :metrics

    def initialize
      @metrics = BitStreamMetrics.new
    end

    def write_bit(_bit)
      raise NotImplementedError, "#{self.class}#write_bit must be implemented"
    end

    def write_byte(value)
      byte = value & 0xFF
      7.downto(0) { |bit| write_bit(((byte >> bit) & 1).zero? ? Bit::FALSE : Bit::TRUE) }
      nil
    end

    def write_bytes(data)
      raise InvalidArgumentError, "Data must not be nil." if data.nil?

      data.each_byte { |byte| write_byte(byte) }
      nil
    end

    def write_bits(bits)
      bits.each { |bit| write_bit(bit) }
      nil
    end

    def flush_bits
      raise NotImplementedError, "#{self.class}#flush_bits must be implemented"
    end

    def close
      flush_bits
      nil
    end
  end
end
