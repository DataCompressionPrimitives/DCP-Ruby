# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module BandingTransformer
    module_function

    def write_to(out, values, band_width)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      unless band_width.is_a?(Numeric) && band_width.to_f.positive? && band_width.to_f.finite?
        raise InvalidArgumentError, "Band width must be positive and finite."
      end

      width = band_width.to_f
      origin = 0.0
      unless values.empty?
        origin = values[0].to_f
        values.each { |value| origin = LossyNumericSupport.java_min_f64(origin, value.to_f) }
      end
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_double(out, origin)
      BitStreamCodecSupport.write_double(out, width)
      values.each do |value|
        band = LossyNumericSupport.java_round_double((value.to_f - origin) / width)
        BitStreamCodecSupport.write_int(out, LossyNumericSupport.to_int32(band))
      end
      nil
    end

    def read_from(in_stream)
      count = BitStreamCodecSupport.read_int(in_stream)
      origin = BitStreamCodecSupport.read_double(in_stream)
      band_width = BitStreamCodecSupport.read_double(in_stream)
      if count < 0 || !(band_width > 0.0)
        raise InvalidArgumentError, "Invalid banding header."
      end

      Array.new(count) do
        band = BitStreamCodecSupport.read_int(in_stream)
        origin + (band + 0.5) * band_width
      end
    end
  end
end
