# frozen_string_literal: true

module DCP
  module SpecializedSupport
    module_function

    def trunc_div(numerator, denominator)
      if numerator >= 0
        numerator / denominator
      else
        -((-numerator) / denominator)
      end
    end

    def binary_string(bytes)
      bytes.pack("C*")
    end
  end
end
