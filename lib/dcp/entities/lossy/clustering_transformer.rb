# frozen_string_literal: true

require_relative "../../errors"
require_relative "numeric_support"

module DCP
  module ClusteringTransformer
    module_function

    def write_to(out, values, cluster_count, iterations)
      raise InvalidArgumentError, "Values must not be null." if values.nil?
      if cluster_count < 1 || cluster_count > 256
        raise InvalidArgumentError, "Cluster count must be 1-256: #{cluster_count}"
      end
      raise InvalidArgumentError, "Iterations cannot be negative." if iterations < 0

      minimum = Float::INFINITY
      maximum = -Float::INFINITY
      values.each do |value|
        float_value = value.to_f
        minimum = LossyNumericSupport.java_min_f64(minimum, float_value)
        maximum = LossyNumericSupport.java_max_f64(maximum, float_value)
      end
      if values.empty?
        minimum = 0.0
        maximum = 0.0
      end
      actual_clusters = [cluster_count, values.length].min
      actual_clusters = 1 if actual_clusters < 1
      centroids = Array.new(actual_clusters) do |index|
        if actual_clusters == 1
          (minimum + maximum) / 2.0
        else
          minimum + ((maximum - minimum) * index) / (actual_clusters - 1)
        end
      end
      assignments = Array.new(values.length, 0)
      iterations.times do
        sums = Array.new(actual_clusters, 0.0)
        counts = Array.new(actual_clusters, 0)
        values.each_with_index do |value, index|
          assignment = nearest(centroids, value.to_f)
          assignments[index] = assignment
          sums[assignment] += value.to_f
          counts[assignment] += 1
        end
        actual_clusters.times do |cluster|
          centroids[cluster] = sums[cluster] / counts[cluster] if counts[cluster].positive?
        end
      end
      values.each_with_index do |value, index|
        assignments[index] = nearest(centroids, value.to_f)
      end
      bits_per_cluster = actual_clusters <= 1 ? 1 : (actual_clusters - 1).bit_length
      BitStreamCodecSupport.write_int(out, values.length)
      BitStreamCodecSupport.write_int(out, actual_clusters)
      BitStreamCodecSupport.write_int(out, bits_per_cluster)
      centroids.each { |centroid| BitStreamCodecSupport.write_double(out, centroid) }
      assignments.each { |assignment| BitStreamCodecSupport.write_unsigned(out, assignment, bits_per_cluster) }
      nil
    end

    def nearest(centroids, value)
      best_index = 0
      best_distance = (value - centroids[0]).abs
      (1...centroids.length).each do |index|
        distance = (value - centroids[index]).abs
        if distance < best_distance
          best_distance = distance
          best_index = index
        end
      end
      best_index
    end
    private_class_method :nearest

    def read_from(in_stream)
      count = BitStreamCodecSupport.read_int(in_stream)
      cluster_count = BitStreamCodecSupport.read_int(in_stream)
      bits_per_cluster = BitStreamCodecSupport.read_int(in_stream)
      if count < 0 || cluster_count < 1 || cluster_count > 256 ||
         bits_per_cluster < 1 || bits_per_cluster > 8
        raise InvalidArgumentError, "Invalid clustering header."
      end

      centroids = Array.new(cluster_count) { BitStreamCodecSupport.read_double(in_stream) }
      Array.new(count) do
        cluster = BitStreamCodecSupport.read_unsigned(in_stream, bits_per_cluster)
        if cluster < 0 || cluster >= cluster_count
          raise InvalidArgumentError, "Cluster index out of range: #{cluster}"
        end
        centroids[cluster]
      end
    end
  end
end
