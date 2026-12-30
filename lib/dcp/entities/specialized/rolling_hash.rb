# frozen_string_literal: true

require_relative "../../errors"
require_relative "../../util"

module DCP
  class RollingHash
    attr_reader :window_size

    def initialize(window_size, base)
      raise InvalidArgumentError, "Window size must be positive: #{window_size}" if window_size < 1
      raise InvalidArgumentError, "Hash base must be greater than one: #{base}" if base <= 1

      @window_size = window_size
      @base = base
      power = 1
      (window_size - 1).times { power = BitUtil.to_signed_64(power * @base) }
      @base_power = power
      @hash = 0
    end

    def value
      @hash
    end

    def reset
      @hash = 0
      nil
    end

    def append(value)
      @hash = BitUtil.to_signed_64(@hash * @base + (value & 0xFF))
    end

    def slide(outgoing, incoming)
      @hash = BitUtil.to_signed_64((@hash - (outgoing & 0xFF) * @base_power) * @base + (incoming & 0xFF))
    end
  end
end
