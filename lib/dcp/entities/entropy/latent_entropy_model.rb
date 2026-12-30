# frozen_string_literal: true

module DCP
  # Minimal entropy-model contract for quantized latent residuals.
  module LatentEntropyModel
    def alphabet_size
      raise NotImplementedError, "#{self.class}#alphabet_size must be implemented"
    end

    def probability(_symbol)
      raise NotImplementedError, "#{self.class}#probability must be implemented"
    end

    def length
      alphabet_size
    end
    alias size length
  end
end
