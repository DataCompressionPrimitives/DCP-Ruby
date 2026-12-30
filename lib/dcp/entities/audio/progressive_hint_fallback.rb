# frozen_string_literal: true

# Fallback definition used only when the bit package has not provided ProgressiveHint yet.
unless defined?(DCP::ProgressiveHint)
  module DCP
    # Immutable hint for progressive decoders: logical unit count plus optional bit and
    # quality-layer cutoffs.
    class ProgressiveHint
      UNBOUNDED_BITS = -1
      UNBOUNDED_QUALITY_LAYER = -1

      attr_reader :logical_unit_count, :max_bits_to_read, :max_quality_layer

      def initialize(logical_unit_count, max_bits_to_read = nil, max_quality_layer = nil, **options)
        unknown = options.keys - %i[max_bits_to_read max_quality_layer]
        raise InvalidArgumentError, "Unknown ProgressiveHint options: #{unknown.join(', ')}" unless unknown.empty?

        max_bits_to_read = options[:max_bits_to_read] if options.key?(:max_bits_to_read)
        max_quality_layer = options[:max_quality_layer] if options.key?(:max_quality_layer)

        if logical_unit_count < 0
          raise InvalidArgumentError,
                "Logical unit count must be non-negative: #{logical_unit_count}"
        end
        if !max_bits_to_read.nil? && max_bits_to_read < 0
          raise InvalidArgumentError, "Max bits to read must be non-negative: #{max_bits_to_read}"
        end
        if !max_quality_layer.nil? && max_quality_layer < 0
          raise InvalidArgumentError,
                "Max quality layer must be non-negative: #{max_quality_layer}"
        end

        @logical_unit_count = logical_unit_count
        @max_bits_to_read = max_bits_to_read.nil? ? UNBOUNDED_BITS : max_bits_to_read
        @max_quality_layer = max_quality_layer.nil? ? UNBOUNDED_QUALITY_LAYER : max_quality_layer
        freeze
      end

      def self.with_limits(logical_unit_count, max_bits_to_read = nil, max_quality_layer = nil,
                           **options)
        new(logical_unit_count, max_bits_to_read, max_quality_layer, **options)
      end

      def has_max_bits_to_read?
        @max_bits_to_read >= 0
      end

      def has_max_quality_layer?
        @max_quality_layer >= 0
      end
      alias has_max_bits_to_read has_max_bits_to_read?
      alias has_max_quality_layer has_max_quality_layer?

      def allows_quality_layer(quality_layer)
        if quality_layer < 0
          raise InvalidArgumentError, "Quality layer must be non-negative: #{quality_layer}"
        end

        !has_max_quality_layer? || quality_layer <= @max_quality_layer
      end

      def bit_limit_reached?(bits_read)
        if bits_read < 0
          raise InvalidArgumentError, "Bits read must be non-negative: #{bits_read}"
        end

        has_max_bits_to_read? && bits_read >= @max_bits_to_read
      end
      alias bit_limit_reached bit_limit_reached?

      def remaining_bits(bits_read)
        if bits_read < 0
          raise InvalidArgumentError, "Bits read must be non-negative: #{bits_read}"
        end
        return UNBOUNDED_BITS unless has_max_bits_to_read?

        [0, @max_bits_to_read - bits_read].max
      end

      def ==(other)
        other.is_a?(ProgressiveHint) &&
          @logical_unit_count == other.logical_unit_count &&
          @max_bits_to_read == other.max_bits_to_read &&
          @max_quality_layer == other.max_quality_layer
      end
      alias eql? ==

      def hash
        [@logical_unit_count, @max_bits_to_read, @max_quality_layer].hash
      end

      def to_s
        "ProgressiveHint{logicalUnitCount=#{@logical_unit_count}, " \
          "maxBitsToRead=#{@max_bits_to_read}, maxQualityLayer=#{@max_quality_layer}}"
      end
    end
  end
end
