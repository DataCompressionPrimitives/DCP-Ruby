# frozen_string_literal: true

module DCP
  class MockBitInputStream < BitInputStream
    attr_reader :bit_string

    def initialize(bit_string)
      super()
      raise InvalidArgumentError, "Given BitString is nil." if bit_string.nil?

      @bit_string = bit_string
      @bit_iter = 0
    end

    def read_bit
      raise InvalidStateError, "No more bits to read." if @bit_iter >= @bit_string.length

      value = Bit.from_str(@bit_string[@bit_iter])
      @bit_iter += 1
      value
    end

    def to_s
      @bit_string
    end
  end
end
