# frozen_string_literal: true

module DCP
  # Pose-space deformation matrix blending and point transformation helpers.
  module PoseSpaceDeformation
    MATRIX_ENTRIES = 16

    module_function

    def blend_matrices(matrices, weights)
      if matrices.nil? || weights.nil? || matrices.empty? || matrices.length != weights.length
        raise InvalidArgumentError,
              "Matrices and weights must be non-empty and equal length."
      end

      blended = Array.new(MATRIX_ENTRIES, 0.0)
      total_weight = 0.0
      matrices.each_with_index do |matrix, index|
        if matrix.nil? || matrix.length != MATRIX_ENTRIES
          raise InvalidArgumentError,
                "Pose matrices must contain #{MATRIX_ENTRIES} entries."
        end
        weight = weights[index]
        unless weight.is_a?(Numeric) && weight.to_f.finite? && weight >= 0.0
          raise InvalidArgumentError, "Pose weights must be finite and non-negative."
        end

        total_weight += weight.to_f
      end
      if total_weight <= 0.0
        raise InvalidArgumentError, "Pose weight sum must be positive."
      end

      MATRIX_ENTRIES.times do |entry|
        sum = 0.0
        matrices.each_with_index do |matrix, index|
          value = matrix[entry]
          unless value.is_a?(Numeric) && value.to_f.finite?
            raise InvalidArgumentError, "Pose matrix entries must be finite."
          end

          weight = weights[index].to_f / total_weight
          sum += value.to_f * weight
        end
        blended[entry] = sum
      end
      blended
    end

    def transform_point(matrix, x, y, z)
      if matrix.nil? || matrix.length != MATRIX_ENTRIES
        raise InvalidArgumentError,
              "Pose matrix must contain #{MATRIX_ENTRIES} entries."
      end

      x = x.to_f
      y = y.to_f
      z = z.to_f
      w = (matrix[12].to_f * x) + (matrix[13].to_f * y) + (matrix[14].to_f * z) + matrix[15].to_f
      raise InvalidArgumentError, "Point transforms to w=0." if w == 0.0

      [
        ((matrix[0].to_f * x) + (matrix[1].to_f * y) + (matrix[2].to_f * z) + matrix[3].to_f) / w,
        ((matrix[4].to_f * x) + (matrix[5].to_f * y) + (matrix[6].to_f * z) + matrix[7].to_f) / w,
        ((matrix[8].to_f * x) + (matrix[9].to_f * y) + (matrix[10].to_f * z) + matrix[11].to_f) / w
      ]
    end

    def identity
      [1.0, 0.0, 0.0, 0.0,
       0.0, 1.0, 0.0, 0.0,
       0.0, 0.0, 1.0, 0.0,
       0.0, 0.0, 0.0, 1.0]
    end
  end
end
