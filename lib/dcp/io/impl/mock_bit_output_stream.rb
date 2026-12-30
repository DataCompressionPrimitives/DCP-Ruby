# frozen_string_literal: true

module DCP
  class MockBitOutputStream < BitOutputStream
    def initialize(_size = Constants::BITS_IN_A_BUFFER)
      super()
      @bits = +""
    end

    def write_bit(bit)
      @bits << (Bit.from_bool(bit).true? ? "1" : "0")
      nil
    end

    def flush_bits
      remaining = @bits.length % Constants::BITS_IN_A_BYTE
      return nil if remaining.zero?

      @bits << ("0" * (Constants::BITS_IN_A_BYTE - remaining))
      nil
    end

    def bit_string
      @bits.dup
    end

    def to_s
      @bits
    end
  end
end
