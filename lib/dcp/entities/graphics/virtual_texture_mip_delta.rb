# frozen_string_literal: true

module DCP
  # XOR mip-level deltas for virtual-texture pages.
  module VirtualTextureMipDelta
    module_function

    def delta(parent_mip, child_mip)
      validate(parent_mip, child_mip)
      parent = parent_mip.b
      child = child_mip.b
      result = String.new(encoding: Encoding::BINARY, capacity: parent.bytesize)
      parent.bytesize.times do |index|
        result << (parent.getbyte(index) ^ child.getbyte(index))
      end
      result
    end

    def apply(parent_mip, delta)
      validate(parent_mip, delta)
      parent = parent_mip.b
      delta_bytes = delta.b
      result = String.new(encoding: Encoding::BINARY, capacity: parent.bytesize)
      parent.bytesize.times do |index|
        result << (parent.getbyte(index) ^ delta_bytes.getbyte(index))
      end
      result
    end

    def validate(first, second)
      if first.nil? || second.nil?
        raise InvalidArgumentError, "Mip arrays must not be null."
      end
      unless first.is_a?(String) && second.is_a?(String)
        raise InvalidArgumentError, "Mip arrays must be byte strings."
      end
      if first.bytesize != second.bytesize
        raise InvalidArgumentError, "Mip arrays must have equal lengths."
      end
    end
    private_class_method :validate
  end
end
