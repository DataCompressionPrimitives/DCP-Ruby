# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module EigenvalueSampler
    POWER_ITERATIONS = 64

    Projection = Struct.new(:rows, :dimension, :components, :mean, :basis, :projections)

    module_function

    def sample(data, components)
      projection = compute_projection(data, components)
      reconstruct(
        projection.rows, projection.dimension, projection.components,
        projection.mean, projection.basis, projection.projections
      )
    end

    def write_to(out, data, components)
      projection = compute_projection(data, components)
      BitStreamCodecSupport.write_int(out, projection.rows)
      BitStreamCodecSupport.write_int(out, projection.dimension)
      BitStreamCodecSupport.write_int(out, projection.components)
      return nil if projection.rows.zero? && projection.dimension.zero?

      BitStreamCodecSupport.write_doubles(out, projection.mean)
      projection.basis.each { |vector| BitStreamCodecSupport.write_doubles(out, vector) }
      projection.projections.each { |values| BitStreamCodecSupport.write_doubles(out, values) }
      nil
    end

    def read_from(in_stream)
      rows = BitStreamCodecSupport.read_int(in_stream)
      dimension = BitStreamCodecSupport.read_int(in_stream)
      components = BitStreamCodecSupport.read_int(in_stream)
      return [] if rows.zero? && dimension.zero?
      if rows < 0 || dimension < 1 || components < 0 || components > dimension
        raise InvalidArgumentError, "Invalid eigenvalue sampler header."
      end

      mean = BitStreamCodecSupport.read_doubles(in_stream)
      raise InvalidArgumentError, "Invalid mean dimension." if mean.length != dimension

      basis = Array.new(components) do
        vector = BitStreamCodecSupport.read_doubles(in_stream)
        raise InvalidArgumentError, "Invalid basis vector dimension." if vector.length != dimension

        vector
      end
      projections = Array.new(rows) do
        values = BitStreamCodecSupport.read_doubles(in_stream)
        raise InvalidArgumentError, "Invalid projection dimension." if values.length != components

        values
      end
      reconstruct(rows, dimension, components, mean, basis, projections)
    end

    def reconstruct(rows, dimension, components, mean, basis, projections)
      Array.new(rows) do |row|
        restored = mean[0, dimension].dup
        components.times do |component|
          dimension.times do |dim|
            restored[dim] += projections[row][component] * basis[component][dim]
          end
        end
        restored
      end
    end
    private_class_method :reconstruct

    def compute_projection(data, components)
      raise InvalidArgumentError, "Data must not be null." if data.nil?
      return Projection.new(0, 0, 0, [], [], []) if data.empty?

      dimension = data[0].length
      raise InvalidArgumentError, "Dimension must be positive." if dimension.zero?
      if components < 0 || components > dimension
        raise InvalidArgumentError, "Components must be in range 0-#{dimension}: #{components}"
      end

      rows = data.length
      data.each do |row|
        raise InvalidArgumentError, "Invalid data dimension." if row.nil? || row.length != dimension
      end
      mean = Array.new(dimension, 0.0)
      data.each do |row|
        dimension.times { |dim| mean[dim] += row[dim].to_f }
      end
      dimension.times { |dim| mean[dim] /= rows }
      covariance = Array.new(dimension) { Array.new(dimension, 0.0) }
      data.each do |row|
        dimension.times do |first|
          centered_first = row[first].to_f - mean[first]
          first.upto(dimension - 1) do |second|
            covariance[first][second] += centered_first * (row[second].to_f - mean[second])
          end
        end
      end
      dimension.times do |first|
        first.upto(dimension - 1) do |second|
          covariance[first][second] /= rows
          covariance[second][first] = covariance[first][second]
        end
      end
      basis = Array.new(components) do |component|
        vector = Array.new(dimension, 0.0)
        vector[component % dimension] = 1.0
        POWER_ITERATIONS.times do
          next_vector = multiply(covariance, vector)
          norm_value = norm(next_vector)
          if norm_value < 1e-12
            vector = Array.new(dimension, 0.0)
            break
          end
          vector = Array.new(dimension) { |dim| next_vector[dim] / norm_value }
        end
        eigenvalue = dot(vector, multiply(covariance, vector))
        dimension.times do |first|
          dimension.times do |second|
            covariance[first][second] -= eigenvalue * vector[first] * vector[second]
          end
        end
        vector
      end
      projections = Array.new(rows) do |row|
        Array.new(components) do |component|
          projection = 0.0
          dimension.times do |dim|
            projection += (data[row][dim].to_f - mean[dim]) * basis[component][dim]
          end
          projection
        end
      end
      Projection.new(rows, dimension, components, mean, basis, projections)
    end
    private_class_method :compute_projection

    def multiply(matrix, vector)
      Array.new(vector.length) do |row|
        sum = 0.0
        vector.length.times { |column| sum += matrix[row][column] * vector[column] }
        sum
      end
    end
    private_class_method :multiply

    def dot(first, second)
      sum = 0.0
      first.length.times { |index| sum += first[index] * second[index] }
      sum
    end
    private_class_method :dot

    def norm(values)
      Math.sqrt(dot(values, values))
    end
    private_class_method :norm
  end
end
