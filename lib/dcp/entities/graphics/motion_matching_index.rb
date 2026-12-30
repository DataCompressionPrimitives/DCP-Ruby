# frozen_string_literal: true

module DCP
  # Immutable feature index for nearest-neighbour motion-matching queries.
  class MotionMatchingIndex
    # Immutable nearest-neighbour match result.
    class Match
      attr_reader :index, :distance

      def initialize(index, distance)
        @index = index
        @distance = distance
        freeze
      end

      def ==(other)
        other.is_a?(Match) && @index == other.index && @distance == other.distance
      end
      alias eql? ==

      def hash
        [@index, @distance].hash
      end
    end

    attr_reader :size, :dimensions

    def initialize(features)
      if features.nil? || features.empty?
        raise InvalidArgumentError, "Features must not be null or empty."
      end

      @dimensions = features[0].nil? ? 0 : features[0].length
      if @dimensions <= 0
        raise InvalidArgumentError, "Feature dimension must be positive."
      end

      @features = features.map do |row|
        if row.nil? || row.length != @dimensions
          raise InvalidArgumentError, "Feature rows must have equal dimensions."
        end

        row.map do |value|
          unless value.is_a?(Numeric) && value.to_f.finite?
            raise InvalidArgumentError, "Feature values must be finite."
          end

          value.to_f
        end.freeze
      end.freeze
      @size = @features.length
    end

    def find_nearest(query)
      if query.nil? || !query.respond_to?(:length) || query.length != @dimensions
        raise InvalidArgumentError, "Query must match the feature dimension."
      end
      query = query.map do |value|
        unless value.is_a?(Numeric) && value.to_f.finite?
          raise InvalidArgumentError, "Query values must be finite."
        end

        value.to_f
      end

      best = 0
      best_distance = distance(@features[0], query)
      (1...@features.length).each do |row|
        candidate = distance(@features[row], query)
        if candidate < best_distance
          best_distance = candidate
          best = row
        end
      end
      Match.new(best, best_distance)
    end

    def distance(left, right)
      squared = 0.0
      left.each_index do |index|
        difference = left[index] - right[index]
        squared += difference * difference
      end
      Math.sqrt(squared)
    end
    private :distance
  end
end
