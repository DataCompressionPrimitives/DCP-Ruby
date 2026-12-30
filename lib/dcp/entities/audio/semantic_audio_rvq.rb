# frozen_string_literal: true

require_relative "progressive_hint_fallback"
require_relative "factorized_rvq"

module DCP
  # Semantic-first multi-scale audio RVQ frame coding.
  module SemanticAudioRvq
    DIMENSION_BITS = Constants::BITS_IN_A_SHORT
    TOKEN_BITS = Constants::BITS_IN_A_SHORT
    COUNT_BITS = Constants::BITS_IN_A_BYTE
    MAXIMUM_DIMENSION = (1 << DIMENSION_BITS) - 1
    MAXIMUM_COUNT = (1 << COUNT_BITS) - 1
    SKIP_TOKEN = MAXIMUM_DIMENSION
    MAXIMUM_INDEX = SKIP_TOKEN - 1
    HINT_UNSET = Object.new.freeze

    # Immutable semantic token plus per-scale RVQ token lists.
    class Frame
      attr_reader :dimension, :semantic_index

      def initialize(dimension, semantic_index, scale_indices)
        if dimension <= 0 || dimension > MAXIMUM_DIMENSION
          raise InvalidArgumentError,
                "Dimension must be in range 1-#{MAXIMUM_DIMENSION}."
        end
        if semantic_index < 0 || semantic_index > MAXIMUM_INDEX
          raise InvalidArgumentError, "Semantic index is out of range."
        end
        if scale_indices.nil? || scale_indices.length > MAXIMUM_COUNT
          raise InvalidArgumentError, "Scale token list is invalid."
        end

        copied = scale_indices.map do |stage_indices|
          if stage_indices.nil? || stage_indices.length > MAXIMUM_COUNT
            raise InvalidArgumentError, "Scale stage token list is invalid."
          end

          stage_indices.map do |token|
            if token != FactorizedRvq::SKIP &&
               (!token.is_a?(Integer) || token < 0 || token > MAXIMUM_INDEX)
              raise InvalidArgumentError, "Scale token is out of range."
            end

            token
          end.freeze
        end
        @dimension = dimension
        @semantic_index = semantic_index
        @scale_indices = copied.freeze
      end

      def scale_indices
        @scale_indices.map(&:dup)
      end

      def ==(other)
        other.is_a?(Frame) &&
          @dimension == other.dimension &&
          @semantic_index == other.semantic_index &&
          @scale_indices == other.scale_indices
      end
      alias eql? ==

      def hash
        [@dimension, @semantic_index, @scale_indices].hash
      end

      def inspect
        "DCP::SemanticAudioRvq::Frame(dimension=#{@dimension}, " \
          "semantic_index=#{@semantic_index}, scale_indices=#{@scale_indices.inspect})"
      end
    end

    module_function

    def quantize_frame(vector, semantic_codebook, scale_codebooks)
      validate_vector(vector)
      dimension = vector.length
      validate_semantic_codebook(dimension, semantic_codebook)
      validate_scale_codebooks(dimension, scale_codebooks)

      semantic_index = nearest_semantic(vector, semantic_codebook)
      residual = vector.map(&:to_f)
      semantic = semantic_codebook[semantic_index]
      dimension.times { |axis| residual[axis] -= semantic[axis].to_f }
      scale_indices = scale_codebooks.map do |stages|
        result = FactorizedRvq.quantize(residual, stages)
        reconstruction = result.reconstruction
        dimension.times { |axis| residual[axis] -= reconstruction[axis] }
        result.indices
      end
      Frame.new(dimension, semantic_index, scale_indices)
    end

    def reconstruct(frame, semantic_codebook, scale_codebooks, hint = HINT_UNSET)
      prefixes = progressive_reconstruction(frame, semantic_codebook, scale_codebooks, hint)
      prefixes[-1].dup
    end

    def progressive_reconstruction(frame, semantic_codebook, scale_codebooks, hint = HINT_UNSET)
      resolved_hint = resolve_hint(hint)
      validate_frame_and_codebooks(frame, semantic_codebook, scale_codebooks)
      scale_limit =
        if resolved_hint.nil?
          frame.scale_indices.length
        else
          allowed_scale_count(frame.scale_indices.length, resolved_hint)
        end
      progressive_reconstruction_up_to(frame, semantic_codebook, scale_codebooks, scale_limit)
    end

    def write_frame(output, frame, hint = HINT_UNSET)
      resolved_hint = resolve_hint(hint)
      raise InvalidArgumentError, "Frame must not be null." if frame.nil?

      scale_limit =
        if resolved_hint.nil?
          frame.scale_indices.length
        else
          allowed_scale_count(frame.scale_indices.length, resolved_hint)
        end
      write_frame_up_to(output, frame, scale_limit)
    end

    def read_frame(input, hint = HINT_UNSET)
      raise InvalidArgumentError, "Input must not be null." if input.nil?

      resolved_hint = resolve_hint(hint)
      read_frame_up_to(input, resolved_hint)
    end

    def resolve_hint(hint)
      return nil if hint.equal?(HINT_UNSET)
      raise InvalidArgumentError, "Progressive hint must not be null." if hint.nil?
      unless hint.respond_to?(:allows_quality_layer) || hint.respond_to?(:allows_quality_layer?)
        raise InvalidArgumentError, "Progressive hint must provide allows_quality_layer."
      end

      hint
    end

    def allows_quality_layer?(hint, layer)
      if hint.respond_to?(:allows_quality_layer)
        hint.allows_quality_layer(layer)
      else
        hint.allows_quality_layer?(layer)
      end
    end

    def allowed_scale_count(scale_count, hint)
      allowed = 0
      scale_count.times do |scale|
        if allows_quality_layer?(hint, scale + 1)
          allowed += 1
        else
          break
        end
      end
      allowed
    end

    def progressive_reconstruction_up_to(frame, semantic_codebook, scale_codebooks, scale_limit)
      scale_indices = frame.scale_indices
      prefixes = [semantic_codebook[frame.semantic_index].map(&:to_f)]
      scale_limit.times do |scale|
        decoded = FactorizedRvq.reconstruct(scale_indices[scale], scale_codebooks[scale])
        cumulative = prefixes[scale].dup
        cumulative.each_index { |axis| cumulative[axis] += decoded[axis] }
        prefixes << cumulative
      end
      prefixes
    end

    def write_frame_up_to(output, frame, scale_limit)
      raise InvalidArgumentError, "Output must not be null." if output.nil?

      scale_indices = frame.scale_indices
      UnsignedInteger.new(frame.dimension, DIMENSION_BITS).write_to(output)
      UnsignedInteger.new(frame.semantic_index, TOKEN_BITS).write_to(output)
      UnsignedInteger.new(scale_limit, COUNT_BITS).write_to(output)
      scale_limit.times do |scale|
        stage_indices = scale_indices[scale]
        UnsignedInteger.new(stage_indices.length, COUNT_BITS).write_to(output)
        stage_indices.each do |token|
          encoded = token == FactorizedRvq::SKIP ? SKIP_TOKEN : token
          UnsignedInteger.new(encoded, TOKEN_BITS).write_to(output)
        end
      end
      nil
    end

    def read_frame_up_to(input, hint)
      dimension = UnsignedInteger.read_from(input, DIMENSION_BITS).value
      semantic_index = UnsignedInteger.read_from(input, TOKEN_BITS).value
      scale_count = UnsignedInteger.read_from(input, COUNT_BITS).value
      scale_limit = hint.nil? ? scale_count : allowed_scale_count(scale_count, hint)
      scale_indices = Array.new(scale_limit) do
        stage_count = UnsignedInteger.read_from(input, COUNT_BITS).value
        Array.new(stage_count) do
          token = UnsignedInteger.read_from(input, TOKEN_BITS).value
          if token == SKIP_TOKEN
            FactorizedRvq::SKIP
          elsif token > MAXIMUM_INDEX
            raise InvalidArgumentError, "Encoded RVQ token is out of range."
          else
            token
          end
        end
      end
      Frame.new(dimension, semantic_index, scale_indices)
    end

    def validate_frame_and_codebooks(frame, semantic_codebook, scale_codebooks)
      raise InvalidArgumentError, "Frame must not be null." if frame.nil?

      validate_semantic_codebook(frame.dimension, semantic_codebook)
      validate_scale_codebooks(frame.dimension, scale_codebooks)
      scale_indices = frame.scale_indices
      if scale_indices.length > scale_codebooks.length
        raise InvalidArgumentError, "Frame scale count exceeds available codebooks."
      end
      if frame.semantic_index >= semantic_codebook.length
        raise InvalidArgumentError, "Semantic token is outside its codebook."
      end
      scale_indices.each_with_index do |stage_indices, scale|
        if stage_indices.length != scale_codebooks[scale].length
          raise InvalidArgumentError, "Frame scale stage count does not match codebooks."
        end
      end
    end

    def nearest_semantic(vector, codebook)
      best = -1
      best_distance = Float::INFINITY
      codebook.each_with_index do |entry, index|
        distance = 0.0
        vector.each_index do |axis|
          difference = vector[axis].to_f - entry[axis].to_f
          distance += difference * difference
        end
        if distance < best_distance
          best_distance = distance
          best = index
        end
      end
      best
    end

    def validate_vector(vector)
      if vector.nil? || vector.empty?
        raise InvalidArgumentError, "Vector must not be null or empty."
      end
      vector.each do |value|
        unless value.is_a?(Numeric) && value.to_f.finite?
          raise InvalidArgumentError, "Vector values must be finite."
        end
      end
    end

    def validate_semantic_codebook(dimension, semantic_codebook)
      if semantic_codebook.nil? || semantic_codebook.empty?
        raise InvalidArgumentError, "Semantic codebook must not be null or empty."
      end
      semantic_codebook.each { |entry| validate_entry(dimension, entry) }
    end

    def validate_scale_codebooks(dimension, scale_codebooks)
      raise InvalidArgumentError, "Scale codebooks must not be null." if scale_codebooks.nil?

      scale_codebooks.each do |stages|
        if stages.nil? || stages.empty?
          raise InvalidArgumentError, "Scale stage list must not be null or empty."
        end
        stages.each do |stage|
          if stage.nil? || stage.empty?
            raise InvalidArgumentError, "Scale codebook stage must not be null or empty."
          end
          stage.each { |entry| validate_entry(dimension, entry) }
        end
      end
    end

    def validate_entry(dimension, entry)
      if entry.nil? || !entry.respond_to?(:length) || entry.length != dimension
        raise InvalidArgumentError, "Codebook entry dimension mismatch."
      end
      entry.each do |value|
        unless value.is_a?(Numeric) && value.to_f.finite?
          raise InvalidArgumentError, "Codebook values must be finite."
        end
      end
    end

    private_class_method :resolve_hint, :allows_quality_layer?, :allowed_scale_count,
                         :progressive_reconstruction_up_to,
                         :write_frame_up_to, :read_frame_up_to, :validate_frame_and_codebooks,
                         :nearest_semantic, :validate_vector, :validate_semantic_codebook,
                         :validate_scale_codebooks, :validate_entry
  end
end
