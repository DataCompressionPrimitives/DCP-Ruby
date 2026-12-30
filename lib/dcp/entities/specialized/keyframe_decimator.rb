# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module KeyframeDecimator
    module_function

    def select_keyframes(times, values, max_error)
      validate(times, values, max_error)
      return [] if times.empty?

      kept = [0]
      anchor = 0
      while anchor < times.length - 1
        farthest = anchor + 1
        candidate = anchor + 2
        while candidate < times.length
          if within_error?(times, values, anchor, candidate, max_error)
            farthest = candidate
          else
            break
          end
          candidate += 1
        end
        kept << farthest
        anchor = farthest
      end
      kept
    end

    def reconstruct(times, values, keyframes)
      if times.nil? || values.nil? || keyframes.nil?
        raise InvalidArgumentError, "Times, values and keyframes must not be null."
      end

      validate(times, values, 0.0)
      if keyframes.empty?
        raise InvalidArgumentError, "Keyframes must not be empty." unless times.empty?

        return []
      end
      keyframes.each_with_index do |keyframe, index|
        if keyframe < 0 || keyframe >= times.length ||
           (index.positive? && keyframe <= keyframes[index - 1])
          raise InvalidArgumentError, "Keyframe indices must be increasing and valid."
        end
      end

      result = Array.new(times.length)
      segment = 0
      times.length.times do |sample|
        while segment + 2 < keyframes.length && keyframes[segment + 1] < sample
          segment += 1
        end
        left = keyframes[segment]
        right = keyframes[[segment + 1, keyframes.length - 1].min]
        if left == right || sample == left
          result[sample] = values[left].dup
        elsif sample == right
          result[sample] = values[right].dup
        else
          alpha = (times[sample] - times[left]) / (times[right] - times[left]).to_f
          result[sample] = Array.new(values[left].length) do |dimension|
            values[left][dimension] + alpha * (values[right][dimension] - values[left][dimension])
          end
        end
      end
      result
    end

    def within_error?(times, values, left, right, max_error)
      duration = (times[right] - times[left]).to_f
      ((left + 1)...right).each do |sample|
        alpha = (times[sample] - times[left]) / duration
        squared = 0.0
        values[left].length.times do |dimension|
          interpolated = values[left][dimension] + alpha * (values[right][dimension] - values[left][dimension])
          error = values[sample][dimension] - interpolated
          squared += error * error
        end
        return false if Math.sqrt(squared) > max_error
      end
      true
    end
    private_class_method :within_error?

    def validate(times, values, max_error)
      raise InvalidArgumentError, "Times and values must not be null." if times.nil? || values.nil?
      raise InvalidArgumentError, "Times and values must have equal lengths." if times.length != values.length
      unless max_error.is_a?(Numeric) && max_error.to_f.finite? && max_error >= 0.0
        raise InvalidArgumentError, "Max error must be non-negative and finite."
      end
      return if values.empty?

      raise InvalidArgumentError, "Value rows must not be null." if values[0].nil?

      dimensions = values[0].length
      times.length.times do |index|
        if index.positive? && !(times[index] > times[index - 1])
          raise InvalidArgumentError, "Times must be strictly increasing."
        end
        if values[index].nil? || values[index].length != dimensions
          raise InvalidArgumentError, "Value rows must have equal dimensions."
        end
      end
    end
    private_class_method :validate
  end
end
