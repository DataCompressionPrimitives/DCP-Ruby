# frozen_string_literal: true

module DCP
  # 3D Gaussian splat cluster-LOD primitives: Morton ordering and parent proxy splats with
  # child position residuals.
  module GaussianSplatLod
    SPATIAL_COMPONENTS = 3

    # Immutable Gaussian splat subset used for LOD clustering.
    class Splat
      attr_reader :packed_rotation, :opacity

      def initialize(position, scale, packed_rotation, opacity, spherical_harmonics)
        if position.nil? || !position.respond_to?(:length) || position.length != SPATIAL_COMPONENTS
          raise InvalidArgumentError,
                "Position must contain #{SPATIAL_COMPONENTS} components."
        end
        if scale.nil? || !scale.respond_to?(:length) || scale.length != SPATIAL_COMPONENTS
          raise InvalidArgumentError,
                "Scale must contain #{SPATIAL_COMPONENTS} components."
        end
        if spherical_harmonics.nil?
          raise InvalidArgumentError, "Spherical harmonics must not be null."
        end

        @position = position.map(&:to_f).freeze
        @scale = scale.map(&:to_f).freeze
        @packed_rotation = packed_rotation
        @opacity = opacity.to_f
        @spherical_harmonics = spherical_harmonics.map(&:to_f).freeze
      end

      def position
        @position.dup
      end

      def scale
        @scale.dup
      end

      def spherical_harmonics
        @spherical_harmonics.dup
      end

      def ==(other)
        other.is_a?(Splat) &&
          @position == other.position &&
          @scale == other.scale &&
          @packed_rotation == other.packed_rotation &&
          @opacity == other.opacity &&
          @spherical_harmonics == other.spherical_harmonics
      end
      alias eql? ==

      def hash
        [@position, @scale, @packed_rotation, @opacity, @spherical_harmonics].hash
      end
    end

    # Immutable cluster with parent proxy and exact child position residuals.
    class Cluster
      def initialize(parent, children, position_residuals)
        @parent = parent
        @children = children.dup.freeze
        @position_residuals = position_residuals.map { |r| r.map(&:to_f).freeze }.freeze
      end

      attr_reader :parent

      def children
        @children.dup
      end

      def position_residuals
        @position_residuals.map(&:dup)
      end

      def child_count
        @children.length
      end

      # Reconstructs exact child positions as parent position plus residual.
      def reconstruct_child_positions
        parent_position = @parent.position
        @position_residuals.map do |residual|
          Array.new(SPATIAL_COMPONENTS) { |axis| parent_position[axis] + residual[axis] }
        end
      end
    end

    module_function

    def sort_by_morton(splats)
      raise InvalidArgumentError, "Splats must not be null." if splats.nil?
      return [] if splats.empty?

      splats.each { |splat| raise InvalidArgumentError, "Splat must not be null." if splat.nil? }

      minimum = [Float::INFINITY, Float::INFINITY, Float::INFINITY]
      maximum = [-Float::INFINITY, -Float::INFINITY, -Float::INFINITY]
      splats.each do |splat|
        position = splat.position
        SPATIAL_COMPONENTS.times do |axis|
          minimum[axis] = [minimum[axis], position[axis]].min
          maximum[axis] = [maximum[axis], position[axis]].max
        end
      end

      maximum_coordinate = (1 << Morton3D::BITS_PER_COORDINATE) - 1
      x = []
      y = []
      z = []
      splats.each do |splat|
        position = splat.position
        x << quantize(position[0], minimum[0], maximum[0], maximum_coordinate)
        y << quantize(position[1], minimum[1], maximum[1], maximum_coordinate)
        z << quantize(position[2], minimum[2], maximum[2], maximum_coordinate)
      end
      order = Morton3D.sort_order(x, y, z)
      order.map { |index| splats[index] }
    end

    def build_clusters(splats, cluster_size)
      raise InvalidArgumentError, "Splats must not be null." if splats.nil?
      if cluster_size <= 0
        raise InvalidArgumentError, "Cluster size must be positive: #{cluster_size}"
      end
      return [] if splats.empty?

      sorted = sort_by_morton(splats)
      clusters = []
      start = 0
      while start < sorted.length
        finish = [sorted.length, start + cluster_size].min
        clusters << build_cluster(sorted, start, finish)
        start += cluster_size
      end
      clusters
    end

    def build_cluster(sorted, start_index, end_index)
      count = end_index - start_index
      position = Array.new(SPATIAL_COMPONENTS, 0.0)
      scale = Array.new(SPATIAL_COMPONENTS, 0.0)
      opacity = 0.0
      harmonic_count = sorted[start_index].spherical_harmonics.length
      harmonics = Array.new(harmonic_count, 0.0)

      (start_index...end_index).each do |index|
        splat = sorted[index]
        if splat.spherical_harmonics.length != harmonic_count
          raise InvalidArgumentError, "Splat spherical-harmonic lengths must match."
        end

        SPATIAL_COMPONENTS.times do |axis|
          position[axis] += splat.position[axis]
          scale[axis] += splat.scale[axis]
        end
        opacity += splat.opacity
        harmonic_count.times { |harmonic| harmonics[harmonic] += splat.spherical_harmonics[harmonic] }
      end

      parent_position = position.map { |value| value / count }
      parent_scale = scale.map { |value| value / count }
      parent_harmonics = harmonics.map { |value| value / count }
      parent = Splat.new(
        parent_position,
        parent_scale,
        sorted[start_index].packed_rotation,
        opacity / count,
        parent_harmonics
      )
      children = sorted[start_index...end_index]
      residuals = children.map do |child|
        Array.new(SPATIAL_COMPONENTS) { |axis| child.position[axis] - parent_position[axis] }
      end
      Cluster.new(parent, children, residuals)
    end

    def quantize(value, minimum, maximum, maximum_coordinate)
      span = maximum - minimum
      return 0 if span == 0.0

      normalized = (value - minimum) / span
      rounded = (normalized * maximum_coordinate + 0.5).floor
      [[0, rounded].max, maximum_coordinate].min
    end

    private_class_method :build_cluster, :quantize
  end
end
