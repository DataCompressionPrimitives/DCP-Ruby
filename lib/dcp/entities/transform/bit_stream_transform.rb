# frozen_string_literal: true

module DCP
  # Invertible bit-stream pre-/post-filter stage.
  #
  # forward transforms input into output; inverse restores the original stream.
  # Include this module and implement both methods.
  module BitStreamTransform
    def forward(_output, _input, _hint)
      raise NotImplementedError, "#{self.class}#forward must be implemented"
    end

    def inverse(_output, _input, _hint)
      raise NotImplementedError, "#{self.class}#inverse must be implemented"
    end
  end
end
