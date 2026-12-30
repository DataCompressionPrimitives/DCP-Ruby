# frozen_string_literal: true

module DCP
  # Lazily interns keys from an enumerable through a SymbolMultiton.
  class SymbolIterator
    include Enumerable

    def initialize(multiton, keys)
      if multiton.nil? || keys.nil?
        raise InvalidArgumentError, "Multiton and key iterator must not be null."
      end

      @multiton = multiton
      @keys = keys
    end

    def each
      return to_enum(:each) unless block_given?

      @keys.each { |key| yield @multiton.intern(key) }
      self
    end

    def next
      @enumerator ||= to_enum(:each)
      @enumerator.next
    end
  end
end
