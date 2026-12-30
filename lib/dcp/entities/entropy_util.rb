# frozen_string_literal: true

module DCP
  module EntropyUtil
    module_function

    def find_size_of_digits_to_hold(given_value, base)
      raise InvalidArgumentError, "Base must be greater than 1." if base <= 1
      return 1 if given_value == 0

      digits = 0
      value = given_value
      while value > 0
        value /= base
        digits += 1
      end
      digits
    end

    def find_size_of_bits_to_hold_with_complement(given_value)
      bit_count = 0
      bit_shift_value = BitUtil.to_unsigned_64(given_value)
      while bit_shift_value != 0
        bit_shift_value >>= 1
        bit_count += 1
      end
      bit_count
    end

    def find_size_of_bits_to_hold(given_value)
      is_negative = given_value < 0
      magnitude = is_negative ? -given_value : given_value
      bit_count = find_size_of_bits_to_hold_with_complement(magnitude)
      is_negative ? bit_count + 1 : bit_count
    end

    def find_size_of_bits_to_hold_big(given_value)
      is_negative = given_value < 0
      bit_count = given_value.abs.bit_length
      is_negative ? bit_count + 1 : bit_count
    end

    def find_maximum_value_representible(size_in_bits)
      min_size_in_bits = 0
      max_size_in_bits = Constants::BITS_IN_A_INTEGER - 1
      if size_in_bits < min_size_in_bits
        raise InvalidArgumentError,
              "Size lesser than Minimum. Size: #{size_in_bits} Minimum: #{min_size_in_bits}"
      end
      if size_in_bits > max_size_in_bits
        raise InvalidArgumentError,
              "Size greater than Maximum. Size: #{size_in_bits} Maximum: #{max_size_in_bits}"
      end

      (1 << size_in_bits) - 1
    end

    def find_maximum_value_representible_big(size_in_bits)
      raise InvalidArgumentError, "Size lesser than Minimum. Size: #{size_in_bits} Minimum: 0" if size_in_bits < 0

      (1 << size_in_bits) - 1
    end
  end
end
