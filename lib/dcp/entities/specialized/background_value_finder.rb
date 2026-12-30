# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module BackgroundValueFinder
    module_function

    def find_background_value(data)
      raise InvalidArgumentError, "Data must not be empty." if data.nil? || data.empty?

      counts = Array.new(256, 0)
      data.each_byte { |value| counts[value & 0xFF] += 1 }
      best_value = 0
      (1...256).each do |symbol|
        best_value = symbol if counts[symbol] > counts[best_value]
      end
      best_value
    end

    def count_background(data, background)
      raise InvalidArgumentError, "Data must not be null." if data.nil?

      target = background & 0xFF
      count = 0
      data.each_byte { |value| count += 1 if (value & 0xFF) == target }
      count
    end

    def find_foreground_indices(data, background)
      raise InvalidArgumentError, "Data must not be null." if data.nil?

      target = background & 0xFF
      indices = []
      data.each_byte.with_index do |value, index|
        indices << index if (value & 0xFF) != target
      end
      indices
    end
  end
end
