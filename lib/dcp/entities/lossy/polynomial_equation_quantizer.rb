# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"
require_relative "regression_transformer"

module DCP
  module PolynomialEquationQuantizer
    module_function

    def write_to(out, values, degree)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      raise InvalidArgumentError, "Degree must be 0-8: #{degree}" if degree < 0 || degree > 8

      coefficients =
        if degree == 1
          RegressionTransformer.fit_linear(values)
        else
          dimension = degree + 1
          matrix = Array.new(dimension) { Array.new(dimension + 1, 0.0) }
          dimension.times do |row|
            dimension.times do |column|
              total = 0.0
              values.length.times do |index|
                total += LossyNumericSupport.java_pow(index.to_f, row + column)
              end
              matrix[row][column] = total
            end
            rhs = 0.0
            values.each_with_index do |value, index|
              rhs += value.to_f * LossyNumericSupport.java_pow(index.to_f, row)
            end
            matrix[row][dimension] = rhs
          end
          solve(matrix)
        end
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_int(out, degree)
      BitStreamCodecSupport.write_doubles(out, coefficients)
      nil
    end

    def solve(augmented)
      dimension = augmented.length
      matrix = Array.new(dimension) { |row| augmented[row].dup }
      dimension.times do |column|
        pivot = column
        ((column + 1)...dimension).each do |row|
          if matrix[row][column].abs > matrix[pivot][column].abs
            pivot = row
          end
        end
        next if matrix[pivot][column].abs < 1e-12

        matrix[column], matrix[pivot] = matrix[pivot], matrix[column]
        divisor = matrix[column][column]
        (column..dimension).each do |entry|
          matrix[column][entry] /= divisor
        end
        dimension.times do |row|
          next if row == column

          factor = matrix[row][column]
          next if factor.zero?

          (column..dimension).each do |entry|
            matrix[row][entry] -= factor * matrix[column][entry]
          end
        end
      end
      Array.new(dimension) { |index| matrix[index][dimension] }
    end
    private_class_method :solve

    def read_from(in_stream)
      count = BitStreamCodecSupport.read_int(in_stream)
      degree = BitStreamCodecSupport.read_int(in_stream)
      coefficients = BitStreamCodecSupport.read_doubles(in_stream)
      if count < 0 || degree < 0 || degree > 8 || coefficients.length != degree + 1
        raise InvalidArgumentError, "Invalid polynomial header."
      end

      Array.new(count) do |index|
        value = 0.0
        power = 1.0
        coefficients.each do |coefficient|
          value += coefficient * power
          power *= index
        end
        value
      end
    end
  end
end
