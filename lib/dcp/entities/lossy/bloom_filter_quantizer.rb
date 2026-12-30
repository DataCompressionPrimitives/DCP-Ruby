# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../bit"
require_relative "../../util"
require_relative "../bit_stream_codec_support"

module DCP
  class BloomFilterQuantizer
    MIX_INCREMENT = 0x9E3779B97F4A7C15
    HASH_MULTIPLIER = 0xFF51AFD7ED558CCD
    MAX_SIGNED_INT = (1 << 31) - 1

    attr_reader :bit_count, :hash_count

    def initialize(bit_count, hash_count)
      raise InvalidArgumentError, "Bit count must be positive: #{bit_count}" if bit_count < 1
      raise InvalidArgumentError, "Hash count must be positive: #{hash_count}" if hash_count < 1

      @bit_count = bit_count
      @hash_count = hash_count
      @bits = Array.new((bit_count + 7) / 8, 0).pack("C*")
    end

    def bits
      @bits.dup
    end

    def add(value)
      @hash_count.times do |hash_iter|
        position = position(value, hash_iter)
        byte_index = position >> 3
        @bits.setbyte(byte_index, @bits.getbyte(byte_index) | (1 << (position & 7)))
      end
      nil
    end

    def might_contain?(value)
      @hash_count.times do |hash_iter|
        position = position(value, hash_iter)
        return false if (@bits.getbyte(position >> 3) & (1 << (position & 7))).zero?
      end
      true
    end
    alias might_contain might_contain?

    def write_to(bit_output_stream)
      BitStreamCodecSupport.write_unsigned(bit_output_stream, @bit_count, Constants::BITS_IN_AN_INT)
      BitStreamCodecSupport.write_unsigned(bit_output_stream, @hash_count, Constants::BITS_IN_AN_INT)
      @bit_count.times do |bit_index|
        bit_value = (@bits.getbyte(bit_index >> 3) & (1 << (bit_index & 7))) != 0
        bit_output_stream.write_bit(bit_value ? Bit::TRUE : Bit::FALSE)
      end
      nil
    end

    def self.read_from(bit_input_stream)
      bit_count_long = BitStreamCodecSupport.read_unsigned(bit_input_stream, Constants::BITS_IN_AN_INT)
      hash_count_long = BitStreamCodecSupport.read_unsigned(bit_input_stream, Constants::BITS_IN_AN_INT)
      if bit_count_long <= 0 || bit_count_long > MAX_SIGNED_INT
        raise InvalidArgumentError, "Invalid Bloom filter bit count: #{bit_count_long}"
      end
      if hash_count_long <= 0 || hash_count_long > MAX_SIGNED_INT
        raise InvalidArgumentError, "Invalid Bloom filter hash count: #{hash_count_long}"
      end

      decoded = new(bit_count_long, hash_count_long)
      bit_count_long.times do |bit_index|
        next unless bit_input_stream.read_bit.true?

        byte_index = bit_index >> 3
        decoded.instance_variable_get(:@bits).setbyte(
          byte_index,
          decoded.instance_variable_get(:@bits).getbyte(byte_index) | (1 << (bit_index & 7))
        )
      end
      decoded
    end

    private

    def position(value, hash_iter)
      mixed = (value + ((hash_iter + 1) * MIX_INCREMENT)) & Constants::MASK_64
      mixed ^= mixed >> 33
      mixed = (mixed * HASH_MULTIPLIER) & Constants::MASK_64
      mixed ^= mixed >> 33
      mixed % @bit_count
    end
  end
end
