# frozen_string_literal: true

module DCP
  # Unit-quaternion spherical linear interpolation for rotation splines.
  module QuaternionSpline
    COMPONENTS = 4
    LINEAR_BLEND_THRESHOLD = 0.9995

    module_function

    def slerp(start_vector, end_vector, t)
      unless start_vector.is_a?(Array) && end_vector.is_a?(Array) &&
             start_vector.length == COMPONENTS && end_vector.length == COMPONENTS
        raise InvalidArgumentError,
              "Quaternions must be #{COMPONENTS}-element arrays."
      end
      unless t.is_a?(Numeric)
        raise InvalidArgumentError, "Interpolation parameter must be in [0, 1]."
      end
      t = t.to_f
      unless t >= 0.0 && t <= 1.0
        raise InvalidArgumentError, "Interpolation parameter must be in [0, 1]."
      end

      a = normalize(start_vector)
      b = normalize(end_vector)
      dot = (a[0] * b[0]) + (a[1] * b[1]) + (a[2] * b[2]) + (a[3] * b[3])
      clamped_dot = [[-1.0, dot].max, 1.0].min
      adjusted = clamped_dot < 0.0 ? b.map { |value| -value } : b
      adjacency = clamped_dot.abs
      result = Array.new(COMPONENTS, 0.0)
      if adjacency > LINEAR_BLEND_THRESHOLD
        COMPONENTS.times do |index|
          result[index] = a[index] + (t * (adjusted[index] - a[index]))
        end
        return normalize(result)
      end

      theta = Math.acos(clamped_dot)
      sin_theta = Math.sin(theta)
      weight_a = Math.sin((1.0 - t) * theta) / sin_theta
      weight_b = Math.sin(t * theta) / sin_theta
      COMPONENTS.times do |index|
        result[index] = (weight_a * a[index]) + (weight_b * adjusted[index])
      end
      normalize(result)
    end

    def normalize(quaternion)
      norm = 0.0
      quaternion.each do |component|
        unless component.is_a?(Numeric) && component.to_f.finite?
          raise InvalidArgumentError, "Quaternion components must be finite."
        end

        norm += component.to_f * component.to_f
      end
      raise InvalidArgumentError, "Quaternion must have non-zero norm." if norm == 0.0

      length = Math.sqrt(norm)
      quaternion.map { |component| component.to_f / length }
    end

    private_class_method :normalize
  end
end
