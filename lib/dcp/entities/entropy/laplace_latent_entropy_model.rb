# frozen_string_literal: true

require_relative "../../errors"
require_relative "latent_entropy_model"
require_relative "latent_hyperprior"

module DCP
  # Laplace-style latent entropy model whose scale comes from hyperprior side information.
  class LaplaceLatentEntropyModel
    include LatentEntropyModel

    attr_reader :alphabet_size, :scale

    def initialize(alphabet_size, scale)
      unless alphabet_size.is_a?(Integer) && alphabet_size.positive?
        raise InvalidArgumentError, "Alphabet size must be positive."
      end

      resolved_scale =
        case scale
        when LatentHyperprior then scale.scale
        when Numeric then scale.to_f
        end
      if resolved_scale.nil? || resolved_scale.nan? || resolved_scale.infinite? || resolved_scale <= 0.0
        raise InvalidArgumentError, "Scale must be positive and finite."
      end

      @alphabet_size = alphabet_size
      @scale = resolved_scale
      freeze
    end

    def self.with_hyperprior(alphabet_size, hyperprior)
      new(alphabet_size, hyperprior)
    end

    def probability(symbol)
      return 0.0 if symbol < 0 || symbol >= @alphabet_size

      Math.exp(-symbol / @scale)
    end

    def ==(other)
      other.is_a?(LaplaceLatentEntropyModel) &&
        @alphabet_size == other.alphabet_size &&
        @scale == other.scale
    end
    alias eql? ==

    def hash
      [self.class, @alphabet_size, @scale].hash
    end

    def to_s
      "LaplaceLatentEntropyModel(alphabet_size=#{@alphabet_size}, scale=#{@scale})"
    end
    alias inspect to_s
  end
end
