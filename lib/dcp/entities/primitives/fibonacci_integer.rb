# frozen_string_literal: true

module DCP
  class FibonacciInteger
    LONG_MAX = (1 << 63) - 1
    UNSIGNED_2_63 = 1 << 63

    FIBONACCI_NUMBERS = begin
      numbers = [1, 2]
      loop do
        last_value = numbers[-1]
        previous_value = numbers[-2]
        break if last_value > LONG_MAX - previous_value

        numbers << last_value + previous_value
      end
      numbers.freeze
    end

    attr_reader :value

    def initialize(value = 0)
      self.class.validate_value(value)
      @value = value
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.shifted_unsigned_value(value)
      value == LONG_MAX ? UNSIGNED_2_63 : value + 1
    end

    def self.highest_index(shifted_value)
      (FIBONACCI_NUMBERS.length - 1).downto(0) do |index|
        return index if shifted_value >= FIBONACCI_NUMBERS[index]
      end
      -1
    end

    def self.size_in_bits_for_value(value)
      validate_value(value)
      highest_index(shifted_unsigned_value(value)) + 2
    end

    def self.read_from(bit_input_stream)
      shifted_value = 0
      previous_bit_set = false
      fibonacci_index = 0
      loop do
        if fibonacci_index > FIBONACCI_NUMBERS.length + 1
          raise InvalidArgumentError, "Fibonacci value out of range."
        end

        current_bit_set = bit_input_stream.read_bit.true?
        if current_bit_set
          break if previous_bit_set
          if fibonacci_index >= FIBONACCI_NUMBERS.length
            raise InvalidArgumentError, "Fibonacci value out of range."
          end
          shifted_value += FIBONACCI_NUMBERS[fibonacci_index]
          previous_bit_set = true
        else
          previous_bit_set = false
        end
        fibonacci_index += 1
      end
      new(shifted_value - 1)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value)
    end

    def write_to(bit_output_stream)
      shifted_value = self.class.shifted_unsigned_value(@value)
      highest_index = self.class.highest_index(shifted_value)
      digit_bits = Array.new(highest_index + 1, false)
      remaining = shifted_value
      highest_index.downto(0) do |index|
        next if remaining < FIBONACCI_NUMBERS[index]

        digit_bits[index] = true
        remaining -= FIBONACCI_NUMBERS[index]
      end
      (0..highest_index).each do |index|
        bit_output_stream.write_bit(digit_bits[index] ? Bit::TRUE : Bit::FALSE)
      end
      bit_output_stream.write_bit(Bit::TRUE)
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::FibonacciInteger(#{@value})"
    end

    def ==(other)
      case other
      when FibonacciInteger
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
