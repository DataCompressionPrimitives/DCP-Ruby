# frozen_string_literal: true

require_relative "../../errors"

module DCP
  # Shared normalized ANS frequency table and cumulative table helpers.
  module AnsFrequencyTable
    SYMBOL_COUNT = 256
    SCALE_BITS = 12
    TOTAL_FREQUENCY = 1 << SCALE_BITS

    module_function

    def normalize(counts, total_count)
      raise InvalidArgumentError, "Counts must not be null." if counts.nil?
      unless counts.respond_to?(:length) && counts.respond_to?(:[])
        raise InvalidArgumentError, "Counts must be a sequence."
      end
      if counts.length < SYMBOL_COUNT
        raise IndexOutOfBoundsError,
              "Count table too short. Size: #{counts.length}, Required: #{SYMBOL_COUNT}"
      end

      unless total_count.is_a?(Integer) && total_count.positive?
        raise InvalidArgumentError,
              total_count.to_i.zero? ? "Total count must not be zero." : "Total count must be positive."
      end

      present_symbols = []
      SYMBOL_COUNT.times do |symbol|
        count = counts[symbol]
        unless count.is_a?(Integer) && count >= 0
          raise InvalidArgumentError, "Count must be a non-negative integer. Symbol: #{symbol}"
        end
        present_symbols << symbol if count.positive?
      end

      frequencies = Array.new(SYMBOL_COUNT, 0)
      if present_symbols.size == 1
        frequencies[present_symbols.first] = TOTAL_FREQUENCY
        return frequencies
      end
      raise InvalidArgumentError, "No symbols with positive count." if present_symbols.empty?

      sum = 0
      present_symbols.each do |symbol|
        quotient = (counts[symbol] * TOTAL_FREQUENCY) / total_count
        frequency = quotient < 1 ? 1 : quotient
        frequencies[symbol] = frequency
        sum += frequency
      end

      while sum < TOTAL_FREQUENCY
        best_symbol = present_symbols.first
        present_symbols.each do |symbol|
          if counts[symbol] > counts[best_symbol] ||
             (counts[symbol] == counts[best_symbol] && symbol < best_symbol)
            best_symbol = symbol
          end
        end
        frequencies[best_symbol] += 1
        sum += 1
      end

      while sum > TOTAL_FREQUENCY
        best_symbol = nil
        present_symbols.each do |symbol|
          next unless frequencies[symbol] > 1

          if best_symbol.nil? ||
             frequencies[symbol] > frequencies[best_symbol] ||
             (frequencies[symbol] == frequencies[best_symbol] && symbol < best_symbol)
            best_symbol = symbol
          end
        end
        raise InvalidStateError, "Unable to normalize ANS frequencies." if best_symbol.nil?

        frequencies[best_symbol] -= 1
        sum -= 1
      end

      frequencies
    end

    def cumulative(frequencies)
      raise InvalidArgumentError, "Frequencies must not be null." if frequencies.nil?
      unless frequencies.respond_to?(:length) && frequencies.respond_to?(:[])
        raise InvalidArgumentError, "Frequencies must be a sequence."
      end
      if frequencies.length < SYMBOL_COUNT
        raise IndexOutOfBoundsError,
              "Frequency table too short. Size: #{frequencies.length}, Required: #{SYMBOL_COUNT}"
      end

      cumulative = Array.new(SYMBOL_COUNT, 0)
      total = 0
      SYMBOL_COUNT.times do |symbol|
        cumulative[symbol] = total
        total += frequencies[symbol]
      end
      cumulative
    end
  end
end
