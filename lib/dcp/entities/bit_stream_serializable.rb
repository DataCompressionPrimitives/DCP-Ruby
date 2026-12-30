# frozen_string_literal: true

module DCP
  # Contract for values serialized to DCP bit streams.
  module BitStreamSerializable
    def write_to(_output)
      raise NotImplementedError, "#{self.class}#write_to must be implemented"
    end
  end
end
