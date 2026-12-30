# frozen_string_literal: true

require_relative "symbol_iterator"

module DCP
  # Registry maintaining a bijection between keys and unique symbol instances.
  class SymbolMultiton
    include Enumerable

    def initialize(creator = nil, &block)
      resolved_creator = creator || block
      raise InvalidArgumentError, "Symbol creator must not be null." if resolved_creator.nil?
      if resolved_creator.is_a?(Class)
        symbol_class = resolved_creator
        resolved_creator = ->(key) { symbol_class.new(key) }
      end
      unless resolved_creator.respond_to?(:call)
        raise InvalidArgumentError, "Symbol creator must respond to call."
      end

      @creator = resolved_creator
      @symbol_by_key = {}
      @key_by_symbol = {}.compare_by_identity
    end

    def intern(key)
      raise InvalidArgumentError, "Symbol key must not be null." if key.nil?
      return @symbol_by_key[key] if @symbol_by_key.key?(key)

      created = @creator.call(key)
      raise InvalidArgumentError, "Symbol creator returned null." if created.nil?
      if @key_by_symbol.key?(created)
        raise InvalidArgumentError, "Symbol creator reused an existing symbol."
      end

      @symbol_by_key[key] = created
      @key_by_symbol[created] = key
      created
    end

    def get(key)
      @symbol_by_key[key]
    end

    def key_of(symbol)
      unless @key_by_symbol.key?(symbol)
        raise InvalidArgumentError, "Symbol is not registered in this multiton."
      end

      @key_by_symbol[symbol]
    end

    def contains(symbol)
      @key_by_symbol.key?(symbol)
    end

    def contains_key(key)
      @symbol_by_key.key?(key)
    end
    alias include? contains_key

    def size
      @symbol_by_key.size
    end
    alias length size

    def empty?
      @symbol_by_key.empty?
    end

    def symbols
      @symbol_by_key.values
    end

    def each
      return to_enum(:each) unless block_given?

      symbols.each { |symbol| yield symbol }
      self
    end

    def iterator(keys)
      SymbolIterator.new(self, keys)
    end

    def inspect
      "#<DCP::SymbolMultiton size=#{size}>"
    end
  end
end
