# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module VectorQuantizer
    module_function

    def write_to(out, vectors, codebook_size, iterations)
      raise InvalidArgumentError, "Vectors must not be null." if vectors.nil?

      if vectors.empty?
        BitStreamCodecSupport.write_int(out, 0)
        BitStreamCodecSupport.write_int(out, 0)
        BitStreamCodecSupport.write_int(out, 1)
        return nil
      end
      dimension = vectors[0].length
      raise InvalidArgumentError, "Vector dimension must be positive." if dimension.zero?
      if codebook_size < 1 || codebook_size > 256
        raise InvalidArgumentError, "Codebook size must be 1-256: #{codebook_size}"
      end
      raise InvalidArgumentError, "Iterations cannot be negative." if iterations < 0

      vectors.each do |vector|
        raise InvalidArgumentError, "Invalid vector dimension." if vector.nil? || vector.length != dimension
      end
      actual_size = [codebook_size, vectors.length].min
      centroids = Array.new(actual_size) { |cluster| vectors[cluster].map(&:to_f) }
      assignments = Array.new(vectors.length, 0)
      iterations.times do
        sums = Array.new(actual_size) { Array.new(dimension, 0.0) }
        counts = Array.new(actual_size, 0)
        vectors.each_with_index do |vector, index|
          nearest = nearest(centroids, vector)
          assignments[index] = nearest
          counts[nearest] += 1
          dimension.times { |dim| sums[nearest][dim] += vector[dim].to_f }
        end
        actual_size.times do |cluster|
          next unless counts[cluster].positive?

          centroids[cluster] = Array.new(dimension) do |dim|
            sums[cluster][dim] / counts[cluster]
          end
        end
      end
      vectors.each_with_index do |vector, index|
        assignments[index] = nearest(centroids, vector)
      end
      bits_per_index = actual_size <= 1 ? 1 : (actual_size - 1).bit_length
      BitStreamCodecSupport.write_int(out, vectors.length)
      BitStreamCodecSupport.write_int(out, dimension)
      BitStreamCodecSupport.write_int(out, actual_size)
      BitStreamCodecSupport.write_int(out, bits_per_index)
      centroids.each do |centroid|
        centroid.each { |value| BitStreamCodecSupport.write_double(out, value) }
      end
      assignments.each do |assignment|
        BitStreamCodecSupport.write_unsigned(out, assignment, bits_per_index)
      end
      nil
    end

    def nearest(centroids, vector)
      best_index = 0
      best_distance = distance(centroids[0], vector)
      (1...centroids.length).each do |index|
        current_distance = distance(centroids[index], vector)
        if current_distance < best_distance
          best_distance = current_distance
          best_index = index
        end
      end
      best_index
    end
    private_class_method :nearest

    def distance(first, second)
      sum = 0.0
      first.length.times do |dim|
        difference = first[dim].to_f - second[dim].to_f
        sum += difference * difference
      end
      sum
    end
    private_class_method :distance

    def read_from(in_stream)
      vector_count = BitStreamCodecSupport.read_int(in_stream)
      dimension = BitStreamCodecSupport.read_int(in_stream)
      codebook_size = BitStreamCodecSupport.read_int(in_stream)
      return [] if vector_count.zero? && dimension.zero?
      if vector_count < 0 || dimension < 1 || codebook_size < 1 || codebook_size > 256
        raise InvalidArgumentError, "Invalid vector quantizer header."
      end

      bits_per_index = BitStreamCodecSupport.read_int(in_stream)
      if bits_per_index < 1 || bits_per_index > 8
        raise InvalidArgumentError, "Invalid vector index width."
      end

      centroids = Array.new(codebook_size) do
        Array.new(dimension) { BitStreamCodecSupport.read_double(in_stream) }
      end
      Array.new(vector_count) do
        cluster = BitStreamCodecSupport.read_unsigned(in_stream, bits_per_index)
        if cluster < 0 || cluster >= codebook_size
          raise InvalidArgumentError, "Vector index out of range: #{cluster}"
        end
        centroids[cluster].dup
      end
    end
  end
end
