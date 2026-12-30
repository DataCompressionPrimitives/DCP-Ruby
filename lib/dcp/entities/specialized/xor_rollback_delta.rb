# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module XorRollbackDelta
    module_function

    def delta(base, current)
      validate(base, current)
      Array.new(base.bytesize) do |index|
        base.getbyte(index) ^ current.getbyte(index)
      end.pack("C*")
    end

    def apply(base, delta)
      delta(base, delta)
    end

    def validate(base, other)
      raise InvalidArgumentError, "State arrays must not be null." if base.nil? || other.nil?
      raise InvalidArgumentError, "Rollback state arrays must have equal lengths." if base.bytesize != other.bytesize
    end
    private_class_method :validate
  end
end
