# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"

module DCP
  module DiscreteWaveletTransform
    CDF97_ALPHA = -1.586134342059924
    CDF97_BETA = -0.052980118572961
    CDF97_GAMMA = 0.882911075530934
    CDF97_DELTA = 0.443506852043971
    CDF97_K = 1.230174104914001

    module_function

    def haar_forward(input)
      half = validate_even(input)
      even = Array.new(half, 0.0)
      odd = Array.new(half, 0.0)
      half.times do |index|
        even[index] = input[2 * index].to_f
        odd[index] = input[2 * index + 1].to_f - even[index]
        even[index] += 0.5 * odd[index]
      end
      pack(even, odd)
    end

    def haar_inverse(transformed)
      half = validate_even(transformed)
      even = Array.new(half, 0.0)
      odd = Array.new(half, 0.0)
      half.times do |index|
        even[index] = transformed[index].to_f - 0.5 * transformed[half + index].to_f
        odd[index] = transformed[half + index].to_f + even[index]
      end
      unpack(even, odd)
    end

    def lift53_forward(input)
      half = validate_even(input)
      even = Array.new(half, 0.0)
      odd = Array.new(half, 0.0)
      half.times do |index|
        even[index] = input[2 * index].to_f
        odd[index] = input[2 * index + 1].to_f
      end
      half.times do |index|
        odd[index] -= 0.5 * (even[index] + even[(index + 1) % half])
      end
      half.times do |index|
        even[index] += 0.25 * (odd[(index - 1 + half) % half] + odd[index])
      end
      pack(even, odd)
    end

    def lift53_inverse(transformed)
      half = validate_even(transformed)
      even = Array.new(half, 0.0)
      odd = Array.new(half, 0.0)
      half.times do |index|
        even[index] = transformed[index].to_f
        odd[index] = transformed[half + index].to_f
      end
      half.times do |index|
        even[index] -= 0.25 * (odd[(index - 1 + half) % half] + odd[index])
      end
      half.times do |index|
        odd[index] += 0.5 * (even[index] + even[(index + 1) % half])
      end
      unpack(even, odd)
    end

    def lift97_forward(input)
      half = validate_even(input)
      even = Array.new(half, 0.0)
      odd = Array.new(half, 0.0)
      half.times do |index|
        even[index] = input[2 * index].to_f
        odd[index] = input[2 * index + 1].to_f
      end
      half.times do |index|
        odd[index] += CDF97_ALPHA * (even[index] + even[(index + 1) % half])
      end
      half.times do |index|
        even[index] += CDF97_BETA * (odd[index] + odd[(index - 1 + half) % half])
      end
      half.times do |index|
        odd[index] += CDF97_GAMMA * (even[index] + even[(index + 1) % half])
      end
      half.times do |index|
        even[index] += CDF97_DELTA * (odd[index] + odd[(index - 1 + half) % half])
      end
      half.times do |index|
        even[index] /= CDF97_K
        odd[index] *= CDF97_K
      end
      pack(even, odd)
    end

    def lift97_inverse(transformed)
      half = validate_even(transformed)
      even = Array.new(half, 0.0)
      odd = Array.new(half, 0.0)
      half.times do |index|
        even[index] = transformed[index].to_f * CDF97_K
        odd[index] = transformed[half + index].to_f / CDF97_K
      end
      half.times do |index|
        even[index] -= CDF97_DELTA * (odd[index] + odd[(index - 1 + half) % half])
      end
      half.times do |index|
        odd[index] -= CDF97_GAMMA * (even[index] + even[(index + 1) % half])
      end
      half.times do |index|
        even[index] -= CDF97_BETA * (odd[index] + odd[(index - 1 + half) % half])
      end
      half.times do |index|
        odd[index] -= CDF97_ALPHA * (even[index] + even[(index + 1) % half])
      end
      unpack(even, odd)
    end

    def haar_forward_int(input)
      half = validate_even_int(input)
      even = Array.new(half, 0)
      odd = Array.new(half, 0)
      half.times do |index|
        even[index] = to_int32(input[2 * index])
        odd[index] = to_int32(input[2 * index + 1] - even[index])
        even[index] = to_int32(even[index] + (odd[index] >> 1))
      end
      pack(even, odd)
    end

    def haar_inverse_int(transformed)
      half = validate_even_int(transformed)
      even = Array.new(half, 0)
      odd = Array.new(half, 0)
      half.times do |index|
        even[index] = to_int32(transformed[index])
        odd[index] = to_int32(transformed[half + index])
      end
      half.times do |index|
        even[index] = to_int32(even[index] - (odd[index] >> 1))
      end
      half.times do |index|
        odd[index] = to_int32(odd[index] + even[index])
      end
      unpack(even, odd)
    end

    def lift53_forward_int(input)
      half = validate_even_int(input)
      even = Array.new(half, 0)
      odd = Array.new(half, 0)
      half.times do |index|
        even[index] = to_int32(input[2 * index])
        odd[index] = to_int32(input[2 * index + 1])
      end
      half.times do |index|
        total = to_int32(even[index] + even[(index + 1) % half])
        odd[index] = to_int32(odd[index] - (total >> 1))
      end
      half.times do |index|
        total = to_int32(to_int32(odd[(index - 1 + half) % half] + odd[index]) + 2)
        even[index] = to_int32(even[index] + (total >> 2))
      end
      pack(even, odd)
    end

    def lift53_inverse_int(transformed)
      half = validate_even_int(transformed)
      even = Array.new(half, 0)
      odd = Array.new(half, 0)
      half.times do |index|
        even[index] = to_int32(transformed[index])
        odd[index] = to_int32(transformed[half + index])
      end
      half.times do |index|
        total = to_int32(to_int32(odd[(index - 1 + half) % half] + odd[index]) + 2)
        even[index] = to_int32(even[index] - (total >> 2))
      end
      half.times do |index|
        total = to_int32(even[index] + even[(index + 1) % half])
        odd[index] = to_int32(odd[index] + (total >> 1))
      end
      unpack(even, odd)
    end

    def pack(even, odd)
      even + odd
    end
    private_class_method :pack

    def unpack(even, odd)
      result = Array.new(even.length + odd.length)
      even.length.times do |index|
        result[2 * index] = even[index]
        result[2 * index + 1] = odd[index]
      end
      result
    end
    private_class_method :unpack

    def to_int32(value)
      low = value & Constants::MASK_32
      low >= (1 << 31) ? low - (1 << 32) : low
    end
    private_class_method :to_int32

    def validate_even(input)
      raise InvalidArgumentError, "Input must not be null." if input.nil?
      raise InvalidArgumentError, "Wavelet transform length must be even: #{input.length}" if input.length.odd?

      input.length / 2
    end
    private_class_method :validate_even

    def validate_even_int(input)
      validate_even(input)
    end
    private_class_method :validate_even_int
  end
end
