# frozen_string_literal: true

module DCP
  class VarUnsignedInteger
    attr_reader :unsigned_integer, :size_in_bits, :chunk_size_in_bits, :chunk_value_bits

    def initialize(value, chunk_size_in_bits)
      absolute_min_size_in_bits = 2
      if chunk_size_in_bits < absolute_min_size_in_bits
        raise InvalidArgumentError,
              "Given ChunkSize is Lesser than Absolute Minimum: #{absolute_min_size_in_bits}. " \
              "ChunkSize: #{chunk_size_in_bits}"
      end
      optimum_size_in_bits = Constants::BITS_IN_A_BYTE
      if chunk_size_in_bits < optimum_size_in_bits
        raise InvalidArgumentError,
              "Given ChunkSize is Lesser than Optimum: #{optimum_size_in_bits}. " \
              "Consider Fixed Length. ChunkSize: #{chunk_size_in_bits}"
      end

      @size_in_bits = value.size_in_bits
      if chunk_size_in_bits == @size_in_bits
        raise InvalidArgumentError,
              "Given ChunkSize is Equal to ValueSize: #{@size_in_bits}. Consider Fixed Length."
      end
      if chunk_size_in_bits > @size_in_bits
        raise InvalidArgumentError,
              "Given ChunkSize is Greater Size: #{@size_in_bits}. ChunkSize: #{chunk_size_in_bits}"
      end

      @unsigned_integer = value
      @chunk_size_in_bits = chunk_size_in_bits
      @chunk_value_bits = chunk_size_in_bits - 1
    end

    def self.read_from(bit_input_stream, size_in_bits, chunk_size_in_bits)
      template = new(UnsignedInteger.new(0, size_in_bits), chunk_size_in_bits)
      template.send(:decode, bit_input_stream)
    end

    def value
      @unsigned_integer.value
    end

    def size_in_bits
      @size_in_bits
    end

    def write_to(bit_output_stream)
      chunk_value_bits = @chunk_value_bits
      number_of_chunks = @size_in_bits / chunk_value_bits
      left_over_bits = @size_in_bits % chunk_value_bits
      padded_bits = left_over_bits.zero? ? 0 : chunk_value_bits - left_over_bits
      total_number_of_chunks = number_of_chunks + (padded_bits.positive? ? 1 : 0)

      value_bits = @unsigned_integer.to_a
      total_bits = padded_bits.positive? ? Array.new(padded_bits, Bit::FALSE) + value_bits : value_bits
      total_number_of_chunks.times do |current_chunk|
        next_chunk = current_chunk + 1
        start_index = current_chunk * chunk_value_bits
        end_index = next_chunk * chunk_value_bits
        bit_output_stream.write_bit(next_chunk < total_number_of_chunks ? Bit::TRUE : Bit::FALSE)
        bit_output_stream.write_bits(total_bits[start_index...end_index])
      end
      nil
    end

    def decode(bit_input_stream)
      chunk_value_bits = @chunk_value_bits
      number_of_chunks = @size_in_bits / chunk_value_bits
      left_over_bits = @size_in_bits % chunk_value_bits
      padded_bits = left_over_bits.zero? ? 0 : chunk_value_bits - left_over_bits
      total_number_of_chunks = number_of_chunks + (padded_bits.positive? ? 1 : 0)

      total_bits = []
      read_bits = 0
      (total_number_of_chunks - 1).downto(0) do |chunk_iter|
        sentinel_bit = bit_input_stream.read_bit
        if chunk_iter.zero? && sentinel_bit.true?
          raise InvalidArgumentError,
                "Did not get End Sentinel in TotalChunks: #{total_number_of_chunks}. " \
                "Size: #{@size_in_bits}"
        end
        total_bits.concat(bit_input_stream.read_bits(chunk_value_bits))
        read_bits += chunk_value_bits
        break unless sentinel_bit.true?
      end

      read_integer_bits =
        if @size_in_bits == read_bits
          total_bits[0, read_bits]
        elsif read_bits < @size_in_bits
          Array.new(@size_in_bits - read_bits, Bit::FALSE) + total_bits[0, read_bits]
        else
          bits_to_unpad = read_bits - @size_in_bits
          total_bits[bits_to_unpad, @size_in_bits]
        end
      self.class.new(UnsignedInteger.from_bits(read_integer_bits, @size_in_bits),
                     @chunk_size_in_bits)
    end
    private :decode

    def to_i
      value
    end

    def to_s
      value.to_s
    end

    def inspect
      "#<DCP::VarUnsignedInteger value=#{value} size_in_bits=#{@size_in_bits} " \
        "chunk_size_in_bits=#{@chunk_size_in_bits}>"
    end

    def ==(other)
      case other
      when VarUnsignedInteger
        value == other.value
      when Numeric
        value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      value.hash
    end
  end
end
