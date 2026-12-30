# frozen_string_literal: true

module DCP
  # Streaming codec contract; include and implement encode_to/decode_from.
  module BitStreamCodec
    def encode_to(_output, _input, _hint)
      raise NotImplementedError, "#{self.class}#encode_to must be implemented"
    end

    def decode_from(_input, _output, _hint)
      raise NotImplementedError, "#{self.class}#decode_from must be implemented"
    end
  end

end
