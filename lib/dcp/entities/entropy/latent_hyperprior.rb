# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../bit"
require_relative "../../util/bit_util"
require_relative "../entropy_util"
require_relative "../primitives"
require_relative "../../io"

module DCP
  # Lightweight hyperprior side information: the scale of a Laplace latent residual model.
  class LatentHyperprior
    attr_reader :scale

    def initialize(scale)
      value = scale.is_a?(Numeric) ? scale.to_f : nil
      if value.nil? || value.nan? || value.infinite? || value <= 0.0
        raise InvalidArgumentError, "Hyperprior scale must be positive and finite."
      end

      @scale = value
      freeze
    end

    def self.read_from(bit_input_stream)
      raise InvalidArgumentError, "Input must not be null." if bit_input_stream.nil?

      new(Decimal.read_from(bit_input_stream).double_value)
    end

    def write_to(bit_output_stream)
      raise InvalidArgumentError, "Output must not be null." if bit_output_stream.nil?

      Decimal.new(@scale).write_to(bit_output_stream)
      nil
    end

    def ==(other)
      other.is_a?(LatentHyperprior) && @scale == other.scale
    end
    alias eql? ==

    def hash
      [self.class, @scale].hash
    end

    def to_s
      "LatentHyperprior(scale=#{@scale})"
    end
    alias inspect to_s
  end
end
