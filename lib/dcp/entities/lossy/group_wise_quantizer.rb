# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module GroupWiseQuantizer
    module Format
      INT4 = 0
      INT3 = 1
      NF4 = 2
    end

    NF4_LEVELS = [
      -1.0,
      -0.6961928009986877,
      -0.5250730514526367,
      -0.39491748809814453,
      -0.28444138169288635,
      -0.18477343022823334,
      -0.09105003625154495,
      0.0,
      0.07958029955625534,
      0.16093020141124725,
      0.24611230194568634,
      0.33791524171829224,
      0.44070982933044434,
      0.5626170039176941,
      0.7229568362236023,
      1.0
    ].map { |value| LossyNumericSupport.to_f32(value) }.freeze

    class Quantized
      attr_reader :value_count, :group_size, :format, :outlier_limit,
                  :scales, :codes, :outlier_counts, :outlier_indices, :outlier_values

      def initialize(value_count, group_size, format, outlier_limit,
                     scales, codes, outlier_counts, outlier_indices, outlier_values)
        @value_count = value_count
        @group_size = group_size
        @format = format
        @outlier_limit = outlier_limit
        @scales = scales.dup.freeze
        @codes = codes.dup.freeze
        @outlier_counts = outlier_counts.dup.freeze
        @outlier_indices = outlier_indices.dup.freeze
        @outlier_values = outlier_values.dup.freeze
        freeze
      end

      def group_count
        @scales.length
      end
    end

    module_function

    def quantize(values, group_size, format, outlier_limit)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      if format.nil? || ![Format::INT4, Format::INT3, Format::NF4].include?(format)
        raise InvalidArgumentError, "Format must not be null."
      end
      raise InvalidArgumentError, "Group size must be positive: #{group_size}" if group_size <= 0
      raise InvalidArgumentError, "Outlier limit must be non-negative: #{outlier_limit}" if outlier_limit < 0

      quantized_values = values.map { |value| LossyNumericSupport.to_f32(value.to_f) }
      value_count = quantized_values.length
      group_count = value_count.zero? ? 0 : (value_count + group_size - 1) / group_size
      scales = Array.new(group_count, 0.0)
      codes = Array.new(value_count, 0)
      outlier_counts = Array.new(group_count, 0)
      outlier_indices = Array.new(value_count, 0)
      outlier_values = Array.new(value_count, 0.0)
      maximum_quantized = format == Format::INT3 ? 3 : 7

      group_count.times do |group|
        start = group * group_size
        end_index = [value_count, start + group_size].min
        length = end_index - start
        is_outlier = Array.new(length, false)
        outlier_position = 0
        [outlier_limit, length].min.times do
          best = -1
          best_abs = 0.0
          length.times do |index|
            next if is_outlier[index]

            magnitude = quantized_values[start + index].abs
            if magnitude > best_abs
              best_abs = magnitude
              best = index
            end
          end
          break if best.negative? || best_abs.zero?

          is_outlier[best] = true
          flat_index = start + best
          outlier_indices[start + outlier_position] = flat_index
          outlier_values[start + outlier_position] = quantized_values[flat_index]
          outlier_position += 1
        end
        outlier_counts[group] = outlier_position
        maximum = 0.0
        length.times do |index|
          next if is_outlier[index]

          maximum = LossyNumericSupport.java_max_f32(
            maximum, quantized_values[start + index].abs
          )
        end
        if format == Format::NF4
          scales[group] = maximum
          length.times do |index|
            next if is_outlier[index]

            normalized =
              if maximum.zero?
                0.0
              else
                LossyNumericSupport.to_f32(quantized_values[start + index] / maximum)
              end
            codes[start + index] = nearest_nf4_index(normalized)
          end
        else
          scale =
            if maximum.zero?
              0.0
            else
              LossyNumericSupport.to_f32(maximum / maximum_quantized)
            end
          scales[group] = scale
          length.times do |index|
            next if is_outlier[index]

            quantized =
              if scale.zero?
                0
              else
                ratio = LossyNumericSupport.to_f32(quantized_values[start + index] / scale)
                rounded = LossyNumericSupport.java_round_float(ratio)
                [[-maximum_quantized, rounded].max, maximum_quantized].min
              end
            codes[start + index] = quantized
          end
        end
      end
      Quantized.new(
        value_count, group_size, format, outlier_limit,
        scales, codes, outlier_counts, outlier_indices, outlier_values
      )
    end

    def dequantize(quantized)
      raise InvalidArgumentError, "Quantized values must not be null." if quantized.nil?

      result = Array.new(quantized.value_count, 0.0)
      quantized.group_count.times do |group|
        start = group * quantized.group_size
        end_index = [quantized.value_count, start + quantized.group_size].min
        scale = quantized.scales[group]
        (start...end_index).each do |index|
          result[index] =
            if quantized.format == Format::NF4
              LossyNumericSupport.to_f32(
                NF4_LEVELS[quantized.codes[index] & 0xFF] * scale
              )
            else
              LossyNumericSupport.to_f32(quantized.codes[index] * scale)
            end
        end
        quantized.outlier_counts[group].times do |entry|
          flat = start + entry
          result[quantized.outlier_indices[flat]] = quantized.outlier_values[flat]
        end
      end
      result
    end

    def nearest_nf4_index(value)
      best = 0
      best_distance = LossyNumericSupport::F32_MAX
      NF4_LEVELS.each_with_index do |level, index|
        distance = LossyNumericSupport.to_f32(value - level).abs
        if distance < best_distance
          best_distance = distance
          best = index
        end
      end
      best
    end
    private_class_method :nearest_nf4_index
  end
end
