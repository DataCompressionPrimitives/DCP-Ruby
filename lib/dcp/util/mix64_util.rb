# frozen_string_literal: true

module DCP
  module Mix64Util
    GAMMA = 0x9E3779B97F4A7C15
    MIX_MULTIPLIER_1 = 0xBF58476D1CE4E5B9
    MIX_MULTIPLIER_2 = 0x94D049BB133111EB
    UNIT_DOUBLE_SCALE = 1.0 / 9_007_199_254_740_992.0

    module_function

    def mix(value)
      value = (value + GAMMA) & Constants::MASK_64
      value = ((value ^ (value >> 30)) * MIX_MULTIPLIER_1) & Constants::MASK_64
      value = ((value ^ (value >> 27)) * MIX_MULTIPLIER_2) & Constants::MASK_64
      BitUtil.to_signed_64(value ^ (value >> 31))
    end

    def unit_double(state)
      (BitUtil.to_unsigned_64(state) >> 11).to_f * UNIT_DOUBLE_SCALE
    end

    def bounded_int(state, bound)
      raise InvalidArgumentError, "Bound must be positive." if bound <= 0

      BitUtil.to_unsigned_64(state) % bound
    end
  end
end
