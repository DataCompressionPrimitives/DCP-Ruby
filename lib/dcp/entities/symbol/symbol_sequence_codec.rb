# frozen_string_literal: true

module DCP
  # Canonical Huffman codec for sequences of unique symbol values.
  #
  # Uses the concurrently provided +DCP::CanonicalHuffman+ when available and
  # falls back to an identical built-in implementation otherwise.
  class SymbolSequenceCodec
    MAXIMUM_COUNT = (1 << 31) - 1

    # Minimal canonical Huffman implementation matching the DCP wire format.
    class FallbackHuffman
      MAXIMUM_CODE_BITS = 62

      class Node
        attr_accessor :symbol, :zero, :one

        def initialize
          @symbol = -1
          @zero = nil
          @one = nil
        end

        def leaf?
          @symbol >= 0
        end
      end

      class TreeNode
        attr_reader :weight, :minimum_symbol, :node, :zero, :one

        def initialize(weight, minimum_symbol, node, zero, one)
          @weight = weight
          @minimum_symbol = minimum_symbol
          @node = node
          @zero = zero
          @one = one
        end
      end

      # Immutable canonical code table.
      class Table
        attr_reader :symbols, :lengths, :codes, :maximum_length

        def initialize(symbols, lengths, codes, root, maximum_length)
          @symbols = symbols
          @lengths = lengths
          @codes = codes
          @root = root
          @maximum_length = maximum_length
          @index_by_symbol = {}
          symbols.each_with_index { |symbol, index| @index_by_symbol[symbol] = index }
        end

        def symbol_count
          @symbols.length
        end
        alias length symbol_count

        def symbol_at(index)
          @symbols[index]
        end

        def length_at(index)
          @lengths[index]
        end

        def code_length(symbol)
          index = @index_by_symbol[symbol]
          raise InvalidArgumentError, "Unknown Huffman symbol: #{symbol}" if index.nil?

          @lengths[index]
        end

        def write_symbol(output, symbol)
          index = @index_by_symbol[symbol]
          raise InvalidArgumentError, "Unknown Huffman symbol: #{symbol}" if index.nil?

          length = @lengths[index]
          code = @codes[index]
          (length - 1).downto(0) do |bit|
            output.write_bit(((code >> bit) & 1).zero? ? Bit::FALSE : Bit::TRUE)
          end
          nil
        end

        def read_symbol(input_stream)
          node = @root
          until node.leaf?
            bit = input_stream.read_bit
            one = bit.is_a?(Bit) ? bit.true? : (bit ? true : false)
            next_node = one ? node.one : node.zero
            if next_node.nil?
              raise InvalidArgumentError, "Invalid canonical Huffman code in stream."
            end

            node = next_node
          end
          node.symbol
        end
      end

      class << self
        def build(symbols, weights, maximum_code_bits = MAXIMUM_CODE_BITS)
          if symbols.nil? || weights.nil?
            raise InvalidArgumentError,
                  "Huffman symbols and weights must be non-empty and equal."
          end

          symbol_values = symbols.to_a
          weight_values = weights.to_a
          if symbol_values.empty? || symbol_values.length != weight_values.length
            raise InvalidArgumentError,
                  "Huffman symbols and weights must be non-empty and equal."
          end
          unless maximum_code_bits.is_a?(Integer) &&
                 maximum_code_bits >= 1 && maximum_code_bits <= MAXIMUM_CODE_BITS
            raise InvalidArgumentError, "Invalid maximum Huffman code length."
          end

          position_by_symbol = {}
          heap = []
          symbol_values.each_with_index do |symbol, index|
            weight = weight_values[index]
            raise InvalidArgumentError, "Huffman symbol weights must be positive." if weight <= 0
            if position_by_symbol.key?(symbol)
              raise InvalidArgumentError, "Duplicate Huffman symbol: #{symbol}"
            end

            position_by_symbol[symbol] = index
            leaf = Node.new
            leaf.symbol = symbol
            heap_push(heap, TreeNode.new(weight, symbol, leaf, nil, nil))
          end

          while heap.length > 1
            zero = heap_pop(heap)
            one = heap_pop(heap)
            parent_node = Node.new
            parent_node.zero = zero.node
            parent_node.one = one.node
            combined_weight = zero.weight + one.weight
            combined_minimum = [zero.minimum_symbol, one.minimum_symbol].min
            heap_push(
              heap,
              TreeNode.new(combined_weight, combined_minimum, parent_node, zero, one)
            )
          end

          lengths = Array.new(symbol_values.length, 0)
          assign_lengths(heap[0], lengths, position_by_symbol)
          lengths.each do |length|
            if length < 1 || length > maximum_code_bits
              raise InvalidArgumentError, "Huffman code length out of range: #{length}"
            end
          end
          order = (0...symbol_values.length).sort_by do |index|
            [lengths[index], symbol_values[index]]
          end
          sorted_symbols = order.map { |index| symbol_values[index] }
          sorted_lengths = order.map { |index| lengths[index] }
          build_from_lengths(sorted_symbols, sorted_lengths, maximum_code_bits)
        end

        def from_code_lengths(symbols, lengths)
          if symbols.nil? || lengths.nil?
            raise InvalidArgumentError,
                  "Huffman symbols and lengths must be non-empty and equal."
          end

          symbol_values = symbols.to_a
          length_values = lengths.to_a
          if symbol_values.empty? || symbol_values.length != length_values.length
            raise InvalidArgumentError,
                  "Huffman symbols and lengths must be non-empty and equal."
          end

          order = (0...symbol_values.length).sort_by do |index|
            [length_values[index], symbol_values[index]]
          end
          sorted_symbols = []
          sorted_lengths = []
          order.each do |index|
            length = length_values[index]
            if length < 1 || length > MAXIMUM_CODE_BITS
              raise InvalidArgumentError, "Invalid Huffman code length: #{length}"
            end

            sorted_symbols << symbol_values[index]
            sorted_lengths << length
          end
          build_from_lengths(sorted_symbols, sorted_lengths, MAXIMUM_CODE_BITS)
        end

        private

        def build_from_lengths(symbols, lengths, maximum_code_bits)
          codes = []
          next_code = 0
          previous_length = 0
          maximum_length = 1
          symbols.each_index do |index|
            length = lengths[index]
            if length < 1 || length > maximum_code_bits
              raise InvalidArgumentError, "Huffman code length out of range: #{length}"
            end

            next_code <<= (length - previous_length)
            codes << next_code
            if length < MAXIMUM_CODE_BITS && next_code >= (1 << length)
              raise InvalidArgumentError, "Canonical Huffman table overflows."
            end

            next_code += 1
            previous_length = length
            maximum_length = [maximum_length, length].max
          end

          root = Node.new
          symbols.each_index do |index|
            node = root
            code = codes[index]
            length = lengths[index]
            (length - 1).downto(0) do |bit|
              if node.leaf?
                raise InvalidArgumentError, "Huffman table has a prefix conflict."
              end

              if ((code >> bit) & 1) != 0
                node.one ||= Node.new
                node = node.one
              else
                node.zero ||= Node.new
                node = node.zero
              end
            end
            if node.leaf? || !node.zero.nil? || !node.one.nil?
              raise InvalidArgumentError, "Huffman table has duplicate codes."
            end

            node.symbol = symbols[index]
          end
          Table.new(symbols, lengths, codes, root, maximum_length)
        end

        def assign_lengths(root_tree_node, lengths, position_by_symbol)
          stack = [[root_tree_node, 0]]
          until stack.empty?
            tree_node, depth = stack.pop
            next if tree_node.nil?

            if tree_node.node.leaf?
              position = position_by_symbol[tree_node.node.symbol]
              if position.nil?
                raise InvalidStateError, "Missing Huffman symbol position."
              end

              lengths[position] = [1, depth].max
            else
              stack << [tree_node.one, depth + 1]
              stack << [tree_node.zero, depth + 1]
            end
          end
        end

        def heap_push(heap, entry)
          heap << entry
          index = heap.length - 1
          while index.positive?
            parent = (index - 1) / 2
            break if heap_compare(heap[parent], heap[index]) <= 0

            heap[parent], heap[index] = heap[index], heap[parent]
            index = parent
          end
        end

        def heap_pop(heap)
          top = heap[0]
          last = heap.pop
          unless heap.empty?
            heap[0] = last
            index = 0
            loop do
              left = (index * 2) + 1
              right = left + 1
              smallest = index
              if left < heap.length && heap_compare(heap[left], heap[smallest]).negative?
                smallest = left
              end
              if right < heap.length && heap_compare(heap[right], heap[smallest]).negative?
                smallest = right
              end
              break if smallest == index

              heap[index], heap[smallest] = heap[smallest], heap[index]
              index = smallest
            end
          end
          top
        end

        def heap_compare(left, right)
          comparison = left.weight <=> right.weight
          return comparison unless comparison.zero?

          left.minimum_symbol <=> right.minimum_symbol
        end
      end
    end

    def initialize(symbol_factory = nil, symbol_key = nil, &block)
      resolved_factory = symbol_factory || block
      resolved_key = symbol_key || ->(symbol) { symbol.key }
      if resolved_factory.is_a?(Class)
        symbol_class = resolved_factory
        resolved_factory = ->(key) { symbol_class.new(key) }
      end
      if resolved_key.is_a?(Symbol)
        key_selector = resolved_key
        resolved_key = ->(symbol) { symbol.public_send(key_selector) }
      end
      if resolved_factory.nil? || !resolved_factory.respond_to?(:call) ||
         resolved_key.nil? || !resolved_key.respond_to?(:call)
        raise InvalidArgumentError, "Symbol factory and key must not be null."
      end

      @symbol_factory = resolved_factory
      @symbol_key = resolved_key
    end

    def write_to(output, symbols)
      raise InvalidArgumentError, "Symbol sequence must not be null." if symbols.nil?
      raise InvalidArgumentError, "BitOutputStream must not be null." if output.nil?
      unless symbols.respond_to?(:each)
        raise InvalidArgumentError, "Symbol sequence must be iterable."
      end

      sequence = []
      frequencies = {}
      symbols.each do |symbol|
        raise InvalidArgumentError, "Symbol sequence must not contain null." if symbol.nil?

        key = @symbol_key.call(symbol)
        unless key.is_a?(Integer)
          raise InvalidArgumentError, "Symbol key must be an integer: #{key.inspect}"
        end

        frequencies[key] = (frequencies[key] || 0) + 1
        sequence << symbol
      end

      symbol_count = sequence.length
      if symbol_count > MAXIMUM_COUNT
        raise InvalidArgumentError, "Symbol count out of range: #{symbol_count}"
      end

      UnsignedInteger.new(symbol_count, Constants::BITS_IN_AN_INT).write_to(output)
      return nil if symbol_count.zero?

      ordered_keys = frequencies.keys.sort
      symbols_by_key = ordered_keys
      weights = ordered_keys.map { |key| frequencies[key] }
      huffman_class = canonical_huffman_class
      table = build_huffman_table(huffman_class, symbols_by_key, weights)
      count = huffman_table_symbol_count(table)
      UnsignedInteger.new(count, Constants::BITS_IN_AN_INT).write_to(output)
      count.times do |entry|
        symbol_at = huffman_table_symbol_at(table, entry)
        UnsignedInteger.new(symbol_at & 0xFFFFFFFF, Constants::BITS_IN_AN_INT).write_to(output)
        length_at = huffman_table_length_at(table, entry)
        UnsignedInteger.new(length_at, Constants::BITS_IN_A_SHORT).write_to(output)
      end
      sequence.each do |symbol|
        write_huffman_symbol(table, output, @symbol_key.call(symbol))
      end
      nil
    end

    def read_from(input_stream)
      raise InvalidArgumentError, "BitInputStream must not be null." if input_stream.nil?

      symbol_count_long = UnsignedInteger.read_from(input_stream, Constants::BITS_IN_AN_INT).value
      if symbol_count_long.negative? || symbol_count_long > MAXIMUM_COUNT
        raise InvalidArgumentError, "Symbol count out of range: #{symbol_count_long}"
      end

      symbol_count = symbol_count_long
      result = []
      return result if symbol_count.zero?

      alphabet_size_long = UnsignedInteger.read_from(input_stream, Constants::BITS_IN_AN_INT).value
      if alphabet_size_long < 1 || alphabet_size_long > MAXIMUM_COUNT
        raise InvalidArgumentError,
              "Symbol alphabet size out of range: #{alphabet_size_long}"
      end

      alphabet_size = alphabet_size_long
      symbols_by_key = []
      lengths = []
      alphabet_size.times do
        raw_symbol = UnsignedInteger.read_from(input_stream, Constants::BITS_IN_AN_INT).value
        symbols_by_key << signed_32(raw_symbol)
        lengths << UnsignedInteger.read_from(input_stream, Constants::BITS_IN_A_SHORT).value
      end
      huffman_class = canonical_huffman_class
      table = huffman_class.from_code_lengths(symbols_by_key, lengths)
      symbol_count.times do
        key = read_huffman_symbol(table, input_stream)
        symbol = @symbol_factory.call(key)
        if symbol.nil?
          raise InvalidArgumentError, "Symbol factory returned null for key: #{key}"
        end

        result << symbol
      end
      result
    end

    private

    def canonical_huffman_class
      return DCP::CanonicalHuffman if DCP.const_defined?(:CanonicalHuffman, false)

      candidates = [
        "../codes/statistical/canonical_huffman",
        "../codes/canonical_huffman",
        "../codes/statistical",
        "../codes"
      ]
      candidates.each do |relative|
        begin
          require_relative relative
        rescue LoadError
          next
        end
        return DCP::CanonicalHuffman if DCP.const_defined?(:CanonicalHuffman, false)
      end
      FallbackHuffman
    end

    def build_huffman_table(huffman_class, symbols, weights)
      maximum_bits =
        if huffman_class.const_defined?(:MAXIMUM_CODE_BITS)
          huffman_class::MAXIMUM_CODE_BITS
        else
          62
        end
      build_method = huffman_class.method(:build)
      positional = build_method.parameters.count do |kind, _name|
        kind == :req || kind == :opt
      end
      has_rest = build_method.parameters.any? { |kind, _name| kind == :rest }
      if positional >= 3 || has_rest
        huffman_class.build(symbols, weights, maximum_bits)
      else
        huffman_class.build(symbols, weights)
      end
    end

    def huffman_table_symbol_count(table)
      value =
        if table.respond_to?(:symbol_count)
          table.symbol_count
        elsif table.respond_to?(:symbolCount)
          table.symbolCount
        else
          raise InvalidArgumentError, "Canonical Huffman table has invalid symbol count."
        end
      unless value.is_a?(Integer)
        raise InvalidArgumentError, "Canonical Huffman table has invalid symbol count."
      end

      value
    end

    def huffman_table_symbol_at(table, index)
      value =
        if table.respond_to?(:symbol_at)
          table.symbol_at(index)
        elsif table.respond_to?(:symbolAt)
          table.symbolAt(index)
        else
          raise InvalidArgumentError, "Canonical Huffman table must define symbol_at."
        end
      unless value.is_a?(Integer)
        raise InvalidArgumentError,
              "Canonical Huffman table symbol_at returned a non-integer."
      end

      value
    end

    def huffman_table_length_at(table, index)
      value =
        if table.respond_to?(:length_at)
          table.length_at(index)
        elsif table.respond_to?(:lengthAt)
          table.lengthAt(index)
        else
          raise InvalidArgumentError, "Canonical Huffman table must define length_at."
        end
      unless value.is_a?(Integer)
        raise InvalidArgumentError,
              "Canonical Huffman table length_at returned a non-integer."
      end

      value
    end

    def write_huffman_symbol(table, output, symbol)
      if table.respond_to?(:write_symbol)
        table.write_symbol(output, symbol)
      elsif table.respond_to?(:writeSymbol)
        table.writeSymbol(output, symbol)
      else
        raise InvalidArgumentError, "Canonical Huffman table must define write_symbol."
      end
    end

    def read_huffman_symbol(table, input_stream)
      if table.respond_to?(:read_symbol)
        table.read_symbol(input_stream)
      elsif table.respond_to?(:readSymbol)
        table.readSymbol(input_stream)
      else
        raise InvalidArgumentError, "Canonical Huffman table must define read_symbol."
      end
    end

    def signed_32(value)
      value >= (1 << 31) ? value - (1 << 32) : value
    end
  end
end
