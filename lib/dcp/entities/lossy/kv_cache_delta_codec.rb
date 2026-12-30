# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module KvCacheDeltaCodec
    MAXIMUM_QUANTIZED = 7

    class Hint
      attr_reader :channels, :outlier_limit

      def initialize(channels, outlier_limit)
        raise InvalidArgumentError, "Channels must be positive: #{channels}" if channels <= 0
        raise InvalidArgumentError, "Outlier limit must be non-negative: #{outlier_limit}" if outlier_limit < 0

        @channels = channels
        @outlier_limit = outlier_limit
        freeze
      end
    end

    class Result
      attr_reader :sequence_length, :channels, :outlier_limit, :channel_scales,
                  :codes, :outlier_counts, :outlier_indices, :outlier_values

      def initialize(sequence_length, channels, outlier_limit, channel_scales,
                     codes, outlier_counts, outlier_indices, outlier_values)
        @sequence_length = sequence_length
        @channels = channels
        @outlier_limit = outlier_limit
        @channel_scales = channel_scales.dup.freeze
        @codes = codes.dup.freeze
        @outlier_counts = outlier_counts.dup.freeze
        @outlier_indices = outlier_indices.dup.freeze
        @outlier_values = outlier_values.dup.freeze
        freeze
      end
    end

    module_function

    def encode(values, hint)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Hint must not be null." if hint.nil?

      channels = hint.channels
      if (values.length % channels) != 0
        raise InvalidArgumentError, "Value count must be a multiple of channels."
      end

      sequence_length = values.length / channels
      outlier_limit = hint.outlier_limit
      float_values = values.map { |value| LossyNumericSupport.to_f32(value.to_f) }
      deltas = Array.new(float_values.length, 0.0)
      sequence_length.times do |token|
        channels.times do |channel|
          index = token * channels + channel
          previous = token.zero? ? 0.0 : float_values[index - channels]
          deltas[index] = LossyNumericSupport.to_f32(float_values[index] - previous)
        end
      end

      outlier_counts = Array.new(sequence_length, 0)
      outlier_slots = sequence_length * outlier_limit
      outlier_indices = Array.new(outlier_slots, 0)
      outlier_values = Array.new(outlier_slots, 0.0)
      is_outlier = Array.new(float_values.length, false)
      sequence_length.times do |token|
        base = token * channels
        found = 0
        [outlier_limit, channels].min.times do
          best = -1
          best_abs = 0.0
          channels.times do |channel|
            index = base + channel
            next if is_outlier[index]

            magnitude = deltas[index].abs
            if magnitude > best_abs
              best_abs = magnitude
              best = index
            end
          end
          break if best.negative? || best_abs.zero?

          is_outlier[best] = true
          slot = token * outlier_limit + found
          outlier_indices[slot] = best
          outlier_values[slot] = float_values[best]
          found += 1
        end
        outlier_counts[token] = found
      end

      scales = Array.new(channels, 0.0)
      channels.times do |channel|
        maximum = 0.0
        sequence_length.times do |token|
          index = token * channels + channel
          next if is_outlier[index]

          maximum = LossyNumericSupport.java_max_f32(maximum, deltas[index].abs)
        end
        scales[channel] = LossyNumericSupport.to_f32(maximum / MAXIMUM_QUANTIZED)
      end

      codes = Array.new(float_values.length, 0)
      sequence_length.times do |token|
        channels.times do |channel|
          index = token * channels + channel
          next if is_outlier[index]

          scale = scales[channel]
          next if scale.zero?

          ratio = LossyNumericSupport.to_f32(deltas[index] / scale)
          rounded = LossyNumericSupport.java_round_float(ratio)
          codes[index] = [[-MAXIMUM_QUANTIZED, rounded].max, MAXIMUM_QUANTIZED].min
        end
      end
      Result.new(
        sequence_length, channels, outlier_limit, scales, codes,
        outlier_counts, outlier_indices, outlier_values
      )
    end

    def decode(result)
      raise InvalidArgumentError, "Result must not be null." if result.nil?

      channels = result.channels
      restored = Array.new(result.sequence_length * channels, 0.0)
      result.sequence_length.times do |token|
        channels.times do |channel|
          index = token * channels + channel
          delta = LossyNumericSupport.to_f32(
            result.codes[index] * result.channel_scales[channel]
          )
          previous = token.zero? ? 0.0 : restored[index - channels]
          restored[index] = LossyNumericSupport.to_f32(previous + delta)
        end
        result.outlier_counts[token].times do |entry|
          slot = token * result.outlier_limit + entry
          index = result.outlier_indices[slot]
          restored[index] = result.outlier_values[slot]
        end
      end
      restored
    end
  end
end
