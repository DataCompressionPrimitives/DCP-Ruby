# frozen_string_literal: true

module DCP
  # Mutable occurrence counter paired with an immutable symbol index.
  class SymbolState
    attr_reader :index_value, :occurrences

    def initialize(index_value = 0)
      @index_value = index_value
      @occurrences = 0
    end

    def increment_and_get
      @occurrences += 1
    end

    def number_of_occurrences
      @occurrences
    end
    alias number_of_occurences number_of_occurrences

    def key
      @index_value
    end
  end

  # Abstract base behaviour for unique derivable symbols.
  #
  # The Java/Python +Symbol+ name is exposed as +SymbolValue+ (with +SymbolBase+
  # alias) because defining +DCP::Symbol+ would shadow Ruby's core +::Symbol+
  # constant inside the +DCP+ namespace.
  class SymbolValue
    attr_reader :symbol_state

    def initialize(index_value)
      unless index_value.is_a?(Integer)
        raise InvalidArgumentError, "Symbol index must be an integer. Value: #{index_value.inspect}"
      end

      @symbol_state = SymbolState.new(index_value)
    end

    alias state symbol_state

    def index_value
      @symbol_state.index_value
    end

    def key
      @symbol_state.key
    end

    def increment_and_get
      @symbol_state.increment_and_get
    end

    def number_of_occurrences
      @symbol_state.number_of_occurrences
    end
    alias number_of_occurences number_of_occurrences

    def self.read_from(_bit_input_stream)
      raise NotImplementedError, "#{self}.read_from must be implemented"
    end

    def write_to(_bit_output_stream)
      raise NotImplementedError, "#{self.class}#write_to must be implemented"
    end

    def inspect
      "#<#{self.class} index_value=#{index_value}>"
    end
  end

  SymbolBase = SymbolValue
end
