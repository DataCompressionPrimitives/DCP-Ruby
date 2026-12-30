# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module PeriodicWaveTransformer
    module_function

    def write_to(out, values, period)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Period must be 1-65536: #{period}" if period < 1 || period > 65_536

      sums = Array.new(period, 0.0)
      counts = Array.new(period, 0)
      values.each_with_index do |value, index|
        residue = index % period
        sums[residue] += value.to_f
        counts[residue] += 1
      end
      pattern = Array.new(period) do |residue|
        counts[residue].zero? ? 0.0 : sums[residue] / counts[residue]
      end
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_int(out, period)
      BitStreamCodecSupport.write_doubles(out, pattern)
      nil
    end

    def read_from(in_stream)
      length = BitStreamCodecSupport.read_int(in_stream)
      period = BitStreamCodecSupport.read_int(in_stream)
      pattern = BitStreamCodecSupport.read_doubles(in_stream)
      if length < 0 || period < 1 || pattern.length != period
        raise InvalidArgumentError, "Invalid periodic wave header."
      end

      Array.new(length) { |index| pattern[index % period] }
    end
  end
end
