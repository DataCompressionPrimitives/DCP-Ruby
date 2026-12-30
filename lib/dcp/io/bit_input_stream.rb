# frozen_string_literal: true

module DCP
  class BitInputStream
    attr_reader :metrics

    def initialize
      @metrics = BitStreamMetrics.new
    end

    def read_bit
      raise NotImplementedError, "#{self.class}#read_bit must be implemented"
    end

    def read_byte
      value = 0
      8.times { value = (value << 1) | read_bit.to_i }
      value
    end

    def read_bytes(count)
      raise InvalidArgumentError, "Negative byte count: #{count}" if count.negative?

      String.new(encoding: Encoding::BINARY, capacity: count).tap do |bytes|
        count.times { bytes << read_byte }
      end
    end

    def read_bits(count)
      raise InvalidArgumentError, "Negative bit count: #{count}" if count.negative?

      Array.new(count) { read_bit }
    end

    def skip_bits(count)
      raise InvalidArgumentError, "Negative bit count: #{count}" if count.negative?

      count.times { read_bit }
      nil
    end

    def each_bit
      return to_enum(:each_bit) unless block_given?

      loop { yield read_bit }
    end

    def close
      nil
    end
  end
end
