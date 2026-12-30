# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module FractalTransformer
    module_function

    def write_to(out, values, stride)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Stride must be >= 1: #{stride}" if stride < 1

      coarse_length = values.empty? ? 0 : ((values.length - 1) / stride) + 1
      coarse = Array.new(coarse_length) { |index| values[index * stride] }
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_int(out, stride)
      BitStreamCodecSupport.write_doubles(out, coarse)
      nil
    end

    def read_from(in_stream)
      length = BitStreamCodecSupport.read_int(in_stream)
      stride = BitStreamCodecSupport.read_int(in_stream)
      coarse = BitStreamCodecSupport.read_doubles(in_stream)
      raise InvalidArgumentError, "Invalid fractal transform header." if length < 0 || stride < 1
      if length.positive? && ((length - 1) / stride) >= coarse.length
        raise InvalidArgumentError, "Invalid fractal transform header."
      end

      Array.new(length) do |index|
        coarse_index = index / stride
        if coarse_index + 1 >= coarse.length
          coarse[coarse_index]
        else
          fraction = (index % stride).to_f / stride
          coarse[coarse_index] + fraction * (coarse[coarse_index + 1] - coarse[coarse_index])
        end
      end
    end
  end
end
