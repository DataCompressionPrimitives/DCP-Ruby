# frozen_string_literal: true

module DCP
  # L2-normalized factorized residual vector quantization (RVQ).
  module FactorizedRvq
    # Stage index indicating that the residual was small enough to leave the stage unused.
    SKIP = -1

    # Immutable RVQ selection result.
    class Result
      def initialize(indices, reconstruction)
        @indices = indices.dup.freeze
        @reconstruction = reconstruction.dup.freeze
      end

      def indices
        @indices.dup
      end

      def reconstruction
        @reconstruction.dup
      end

      def ==(other)
        other.is_a?(Result) &&
          @indices == other.indices &&
          @reconstruction == other.reconstruction
      end
      alias eql? ==

      def hash
        [@indices, @reconstruction].hash
      end
    end

    module_function

    def normalize(vector)
      raise InvalidArgumentError, "Vector must not be null." if vector.nil?

      norm = 0.0
      vector.each do |value|
        unless value.is_a?(Numeric) && value.to_f.finite?
          raise InvalidArgumentError, "Vector values must be finite."
        end

        norm += value.to_f * value.to_f
      end
      raise InvalidArgumentError, "Vector must have non-zero norm." if norm == 0.0

      length = Math.sqrt(norm)
      vector.map { |value| value.to_f / length }
    end

    def quantize(vector, codebooks)
      raise InvalidArgumentError, "Vector must not be null." if vector.nil?
      if codebooks.nil? || codebooks.empty?
        raise InvalidArgumentError, "Codebooks must not be null or empty."
      end

      dimension = vector.length
      raise InvalidArgumentError, "Vector must not be empty." if dimension.zero?

      vector.each do |value|
        unless value.is_a?(Numeric) && value.to_f.finite?
          raise InvalidArgumentError, "Vector values must be finite."
        end
      end

      residual = vector.map(&:to_f)
      reconstruction = Array.new(dimension, 0.0)
      indices = Array.new(codebooks.length, 0)
      codebooks.each_with_index do |codebook, stage|
        if codebook.nil? || codebook.empty?
          raise InvalidArgumentError, "Codebook stage must not be empty."
        end

        residual_squared = residual.sum { |value| value * value }
        best = -1
        best_distance = Float::INFINITY
        codebook.each_with_index do |candidate, entry|
          if candidate.nil? || candidate.length != dimension
            raise InvalidArgumentError, "Codebook entry dimension mismatch."
          end

          distance = 0.0
          dimension.times do |axis|
            candidate_value = candidate[axis]
            unless candidate_value.is_a?(Numeric) && candidate_value.to_f.finite?
              raise InvalidArgumentError, "Codebook values must be finite."
            end

            difference = residual[axis] - candidate_value.to_f
            distance += difference * difference
          end
          if distance < best_distance
            best_distance = distance
            best = entry
          end
        end

        if best_distance >= residual_squared
          indices[stage] = SKIP
          next
        end

        indices[stage] = best
        best_entry = codebook[best]
        dimension.times do |axis|
          value = best_entry[axis].to_f
          residual[axis] -= value
          reconstruction[axis] += value
        end
      end
      Result.new(indices, reconstruction)
    end

    def reconstruct(indices, codebooks)
      if indices.nil? || codebooks.nil? ||
         indices.length != codebooks.length || indices.empty?
        raise InvalidArgumentError, "Indices and codebooks must match."
      end

      dimension = -1
      first = codebooks[0]
      if !first.nil? && first.length > 0 && !first[0].nil?
        dimension = first[0].length
      end
      if dimension <= 0
        raise InvalidArgumentError, "Invalid codebook dimensions."
      end

      reconstruction = Array.new(dimension, 0.0)
      codebooks.each_with_index do |codebook, stage|
        raise InvalidArgumentError, "Invalid RVQ index or entry." if codebook.nil?

        index = indices[stage]
        next if index == SKIP

        if index < 0 || index >= codebook.length ||
           codebook[index].nil? || codebook[index].length != dimension
          raise InvalidArgumentError, "Invalid RVQ index or entry."
        end

        entry = codebook[index]
        dimension.times do |axis|
          reconstruction[axis] += entry[axis].to_f
        end
      end
      reconstruction
    end
  end
end
