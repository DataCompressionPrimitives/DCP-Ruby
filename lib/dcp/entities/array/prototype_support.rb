# frozen_string_literal: true

module DCP
  # Reads one value using a prototype's configured serialization parameters.
  module PrototypeSupport
    module_function

    def read_like(prototype, bit_input_stream)
      raise InvalidArgumentError, "Prototype must not be null." if prototype.nil?

      if !prototype.is_a?(Class) && prototype.respond_to?(:read_from) &&
         !prototype.class.respond_to?(:read_from)
        prototype.read_from(bit_input_stream)
      elsif prototype.class.respond_to?(:read_from)
        read_from_class(prototype, bit_input_stream)
      elsif prototype.respond_to?(:read_from)
        prototype.read_from(bit_input_stream)
      else
        raise InvalidArgumentError, "Prototype must define read_from."
      end
    end

    def read_from_class(prototype, bit_input_stream)
      receiver = prototype.is_a?(Class) ? prototype : prototype.class
      reader = receiver.method(:read_from)
      arguments = [bit_input_stream]
      keywords = {}
      reader.parameters.drop(1).each do |kind, name|
        case kind
        when :req
          unless prototype.respond_to?(name)
            raise InvalidArgumentError, "Prototype is missing reader parameter: #{name}"
          end

          arguments << prototype.public_send(name)
        when :opt
          arguments << prototype.public_send(name) if prototype.respond_to?(name)
        when :keyreq, :key
          if prototype.respond_to?(name)
            keywords[name] = prototype.public_send(name)
          elsif kind == :keyreq
            raise InvalidArgumentError, "Prototype is missing reader parameter: #{name}"
          end
        end
      end
      if keywords.empty?
        reader.call(*arguments)
      else
        reader.call(*arguments, **keywords)
      end
    end
    private_class_method :read_from_class
  end
end
