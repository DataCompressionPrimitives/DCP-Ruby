# frozen_string_literal: true

module DCP
  class BoldiVignaInteger
    LONG_MAX = (1 << 63) - 1
    UNSIGNED_2_63 = 1 << 63

    attr_reader :value, :parameter

    def initialize(value = 0, parameter = 1)
      self.class.validate_value(value)
      self.class.validate_parameter(parameter)
      @value = value
      @parameter = parameter
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.validate_parameter(parameter)
      return if parameter >= 1 && parameter <= 15

      raise InvalidArgumentError,
            "Boldi-Vigna parameter k must be in range 1-15. k: #{parameter}"
    end

    def self.floor_log2_of_shifted(value)
      return 63 if value == LONG_MAX

      (value + 1).bit_length - 1
    end

    def self.size_in_bits_for_value(value, parameter = 1)
      validate_value(value)
      validate_parameter(parameter)
      return EliasGammaInteger.size_in_bits_for_value(value) if parameter == 1

      floor_log2 = floor_log2_of_shifted(value)
      h = floor_log2 / parameter
      hk = h * parameter
      bit_count = hk + parameter
      shifted_value = value == LONG_MAX ? UNSIGNED_2_63 : value + 1
      threshold = 1 << hk
      remainder = shifted_value - threshold
      remainder_bits =
        (remainder & Constants::MASK_64) < threshold ? bit_count - 1 : bit_count
      h + 1 + remainder_bits
    end

    def self.read_from(bit_input_stream, parameter = 1)
      validate_parameter(parameter)
      if parameter == 1
        return new(EliasGammaInteger.read_from(bit_input_stream).value, 1)
      end

      h = 0
      while !bit_input_stream.read_bit.true?
        h += 1
        raise InvalidArgumentError, "Boldi-Vigna value out of range." if h > 64
      end
      hk = h * parameter
      raise InvalidArgumentError, "Boldi-Vigna value out of range." if hk > 63

      threshold = 1 << hk
      bit_count = hk + parameter
      first_bits_raw = BitUtil.read_unsigned_long(bit_input_stream, bit_count - 1)
      first_bits = BitUtil.to_unsigned_64(first_bits_raw)
      if first_bits < threshold
        remainder = first_bits
      else
        extra_bit = bit_input_stream.read_bit.to_i
        combined = BitUtil.to_unsigned_64((first_bits << 1) | extra_bit)
        remainder = BitUtil.to_unsigned_64(combined - threshold)
      end
      decoded_value = BitUtil.to_signed_64(BitUtil.to_unsigned_64(threshold + remainder - 1))
      new(decoded_value, parameter)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @parameter)
    end

    def write_to(bit_output_stream)
      if @parameter == 1
        EliasGammaInteger.new(@value).write_to(bit_output_stream)
        return nil
      end

      floor_log2 = self.class.floor_log2_of_shifted(@value)
      h = floor_log2 / @parameter
      hk = h * @parameter
      bit_count = hk + @parameter
      shifted_value = @value == LONG_MAX ? UNSIGNED_2_63 : @value + 1
      threshold = 1 << hk
      remainder = shifted_value - threshold
      h.times { bit_output_stream.write_bit(Bit::FALSE) }
      bit_output_stream.write_bit(Bit::TRUE)
      if (remainder & Constants::MASK_64) < threshold
        BitUtil.write_unsigned_long(bit_output_stream, remainder, bit_count - 1)
      else
        BitUtil.write_unsigned_long(bit_output_stream, remainder + threshold, bit_count)
      end
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::BoldiVignaInteger(#{@value}, #{@parameter})"
    end

    def ==(other)
      case other
      when BoldiVignaInteger
        @value == other.value
      when Numeric
        @value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      @value.hash
    end
  end
end
