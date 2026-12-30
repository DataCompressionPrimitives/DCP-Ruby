# frozen_string_literal: true

require_relative "prototype_support"

module DCP
  # Shared sorted sparse-entry framing for indexed and bounded sparse arrays.
  module SparseArraySupport
    MAXIMUM_COUNT = (1 << 31) - 1

    module_function

    def write_entries(output, entries)
      raise InvalidArgumentError, "BitOutputStream must not be null." if output.nil?
      raise InvalidArgumentError, "Entries must not be null." if entries.nil?

      UnsignedInteger.new(entries.size, 32).write_to(output)
      entries.keys.sort.each do |index|
        UnsignedInteger.new(index, 32).write_to(output)
        entries[index].write_to(output)
      end
      nil
    end

    def read_entries(input, prototype, maximum_index_exclusive)
      raise InvalidArgumentError, "BitInputStream must not be null." if input.nil?

      count = UnsignedInteger.read_from(input, 32).value
      if count.negative? || count > MAXIMUM_COUNT
        raise InvalidArgumentError, "Sparse count out of range: #{count}"
      end

      entries = {}
      count.times do
        index = UnsignedInteger.read_from(input, 32).value
        if index.negative? || index >= maximum_index_exclusive
          raise InvalidArgumentError, "Sparse index out of range: #{index}"
        end
        entries[index] = PrototypeSupport.read_like(prototype, input)
      end
      entries.keys.sort.each_with_object({}) { |index, sorted| sorted[index] = entries[index] }
    end
  end
end
