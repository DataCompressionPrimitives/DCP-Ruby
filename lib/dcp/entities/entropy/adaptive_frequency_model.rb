# frozen_string_literal: true

require_relative "../../errors"

module DCP
  # Shared adaptive order-0 frequency model initialized uniformly over byte symbols.
  class AdaptiveFrequencyModel
    SYMBOL_COUNT = 256
    RESCALE_THRESHOLD = 1 << 15

    attr_reader :total

    def initialize
      @frequencies = Array.new(SYMBOL_COUNT, 1)
      @total = SYMBOL_COUNT
    end

    def frequency(symbol)
      validate_symbol(symbol)
      @frequencies[symbol]
    end

    def cumulative(symbol)
      unless symbol.is_a?(Integer) && symbol >= 0 && symbol <= SYMBOL_COUNT
        raise IndexOutOfBoundsError,
              "Symbol index out of bounds. Symbol: #{symbol}, Size: #{SYMBOL_COUNT}"
      end

      @frequencies.first(symbol).sum
    end

    def symbol_for_value(value)
      unless value.is_a?(Integer)
        raise InvalidArgumentError, "Adaptive model value out of range. Value: #{value.inspect}"
      end

      cumulative = 0
      @frequencies.each_with_index do |frequency, symbol|
        next_value = cumulative + frequency
        return symbol if value < next_value

        cumulative = next_value
      end
      raise InvalidArgumentError, "Adaptive model value out of range. Value: #{value}"
    end

    def update(symbol)
      validate_symbol(symbol)
      @frequencies[symbol] += 1
      @total += 1
      if @total >= RESCALE_THRESHOLD
        @total = 0
        @frequencies.each_index do |index|
          @frequencies[index] = (@frequencies[index] + 1) >> 1
          @total += @frequencies[index]
        end
      end
      nil
    end

    private

    def validate_symbol(symbol)
      unless symbol.is_a?(Integer) && symbol >= 0 && symbol < SYMBOL_COUNT
        raise IndexOutOfBoundsError,
              "Symbol index out of bounds. Symbol: #{symbol}, Size: #{SYMBOL_COUNT}"
      end
    end
  end
end
