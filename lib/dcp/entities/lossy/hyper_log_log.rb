# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../bit"
require_relative "../bit_stream_codec_support"

module DCP
  class HyperLogLog
    MIX_CONSTANT_1 = 0xFF51AFD7ED558CCD
    MIX_CONSTANT_2 = 0xC4CEB9FE1A85EC53

    attr_reader :precision

    def initialize(precision)
      if precision < 4 || precision > 16
        raise InvalidArgumentError, "Precision must be in range 4-16: #{precision}"
      end

      @precision = precision
      @registers = Array.new(1 << precision, 0).pack("C*")
    end

    def registers
      @registers.dup
    end

    def add(value)
      hashed = mix64(value)
      index = hashed >> (64 - @precision)
      remaining = (hashed << @precision) & Constants::MASK_64
      leading_zeros =
        if remaining.zero?
          64 - @precision + 1
        else
          (64 - remaining.bit_length) + 1
        end
      if leading_zeros > @registers.getbyte(index)
        @registers.setbyte(index, [255, leading_zeros].min)
      end
      nil
    end

    def estimate
      register_count = @registers.bytesize
      alpha =
        case register_count
        when 16 then 0.673
        when 32 then 0.697
        when 64 then 0.709
        else 0.7213 / (1.0 + 1.079 / register_count)
        end
      sum = 0.0
      zero_count = 0
      @registers.each_byte do |register|
        value = register & 0xFF
        shift = value & 63
        divisor = 1 << shift
        divisor -= (1 << 64) if divisor >= (1 << 63)
        sum += 1.0 / divisor
        zero_count += 1 if value.zero?
      end
      estimate = alpha * register_count * register_count / sum
      if estimate <= 2.5 * register_count && zero_count.positive?
        estimate = register_count * Math.log(register_count.to_f / zero_count)
      end
      estimate
    end

    def write_to(output)
      BitStreamCodecSupport.write_unsigned(output, @precision, Constants::BITS_IN_A_SHORT)
      BitStreamCodecSupport.write_bytes(output, @registers)
      nil
    end

    def self.read_from(input)
      precision = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_SHORT)
      decoded = new(precision)
      decoded.instance_variable_set(:@registers, input.read_bytes(1 << precision))
      decoded
    end

    def self.mix64(value)
      mixed = value & Constants::MASK_64
      mixed ^= mixed >> 33
      mixed = (mixed * MIX_CONSTANT_1) & Constants::MASK_64
      mixed ^= mixed >> 33
      mixed = (mixed * MIX_CONSTANT_2) & Constants::MASK_64
      mixed ^= mixed >> 33
      mixed & Constants::MASK_64
    end
    private_class_method :mix64

    def mix64(value)
      self.class.send(:mix64, value)
    end
    private :mix64
  end
end
