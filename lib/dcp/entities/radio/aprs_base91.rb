# frozen_string_literal: true

module DCP
  # APRS Base-91 telemetry/coordinate digit encoding using ASCII 33..123.
  module AprsBase91
    BASE = 91
    MINIMUM_CHAR = 33
    MAXIMUM_CHAR = 123
    LONG_MAX = (1 << 63) - 1

    module_function

    def encode(value, digits)
      raise InvalidArgumentError, "Base-91 value must be non-negative." if value < 0
      unless digits.is_a?(Integer) && digits >= 1 && digits <= 10
        raise InvalidArgumentError, "Base-91 digits must be in range 1-10."
      end

      maximum = 1
      digits.times do
        if maximum > LONG_MAX / BASE
          raise InvalidArgumentError, "Base-91 digit count is too large."
        end
        maximum *= BASE
      end
      if value >= maximum
        raise InvalidArgumentError, "Value does not fit in requested Base-91 digits."
      end

      characters = Array.new(digits)
      remaining = value
      (digits - 1).downto(0) do |index|
        characters[index] = (MINIMUM_CHAR + (remaining % BASE)).chr
        remaining /= BASE
      end
      characters.join
    end

    def decode(text)
      if text.nil? || text.empty?
        raise InvalidArgumentError, "Base-91 text must not be null or empty."
      end
      if text.length > 10
        raise InvalidArgumentError, "Base-91 text is too long."
      end

      value = 0
      text.each_char do |character|
        code = character.ord
        if code < MINIMUM_CHAR || code > MAXIMUM_CHAR
          raise InvalidArgumentError, "Invalid Base-91 character: #{code}"
        end

        digit = code - MINIMUM_CHAR
        if value > (LONG_MAX - digit) / BASE
          raise InvalidArgumentError, "Base-91 value overflows long."
        end
        value = (value * BASE) + digit
      end
      value
    end
  end
end
