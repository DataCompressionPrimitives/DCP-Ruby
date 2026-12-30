# frozen_string_literal: true

require_relative "base"

module DCP
  class CanonicalHuffman
    MAXIMUM_CODE_BITS = 62

    class Node
      attr_accessor :symbol, :zero, :one

      def initialize
        @symbol = -1
        @zero = nil
        @one = nil
      end

      def is_leaf?
        @symbol >= 0
      end
      alias leaf? is_leaf?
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

    class Table
      attr_reader :symbols, :lengths, :codes, :maximum_length

      def initialize(symbols, lengths, codes, root, maximum_length)
        @symbols = symbols.freeze
        @lengths = lengths.freeze
        @codes = codes.freeze
        @index_by_symbol = {}
        @symbols.each_with_index { |symbol, index| @index_by_symbol[symbol] = index }
        @root = root
        @maximum_length = maximum_length
      end

      def symbol_count
        @symbols.length
      end
      alias size symbol_count
      alias length symbol_count

      def symbol_at(index)
        validate_index(index)
        @symbols[index]
      end

      def length_at(index)
        validate_index(index)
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

      def read_symbol(input)
        node = @root
        until node.is_leaf?
          node = input.read_bit.true? ? node.one : node.zero
          raise InvalidArgumentError, "Invalid canonical Huffman code in stream." if node.nil?
        end
        node.symbol
      end

      private

      def validate_index(index)
        return if index.is_a?(Integer) && index >= 0 && index < @symbols.length

        raise IndexOutOfBoundsError, "Index out of bounds. Index: #{index}, Size: #{@symbols.length}"
      end
    end

    class << self
      def build(symbols, weights, maximum_code_bits = MAXIMUM_CODE_BITS)
        if symbols.nil? || weights.nil? || symbols.empty? || symbols.length != weights.length
          raise InvalidArgumentError,
                "Huffman symbols and weights must be non-empty and equal."
        end
        if maximum_code_bits < 1 || maximum_code_bits > MAXIMUM_CODE_BITS
          raise InvalidArgumentError, "Invalid maximum Huffman code length."
        end

        position_by_symbol = {}
        queue = StatisticalMinHeap.new do |first, second|
          (first.weight <=> second.weight).nonzero? ||
            (first.minimum_symbol <=> second.minimum_symbol)
        end
        symbols.each_with_index do |symbol, index|
          weight = weights[index]
          raise InvalidArgumentError, "Huffman symbol weights must be positive." if weight <= 0
          raise InvalidArgumentError, "Duplicate Huffman symbol: #{symbol}" if position_by_symbol.key?(symbol)

          position_by_symbol[symbol] = index
          leaf = Node.new
          leaf.symbol = symbol
          queue.push(TreeNode.new(weight, symbol, leaf, nil, nil))
        end

        while queue.size > 1
          zero = queue.pop
          one = queue.pop
          parent_node = Node.new
          parent_node.zero = zero.node
          parent_node.one = one.node
          queue.push(
            TreeNode.new(
              zero.weight + one.weight,
              [zero.minimum_symbol, one.minimum_symbol].min,
              parent_node,
              zero,
              one
            )
          )
        end

        lengths = Array.new(symbols.length, 0)
        assign_lengths(queue.peek, 0, lengths, position_by_symbol)
        lengths.each do |length|
          if length < 1 || length > maximum_code_bits
            raise InvalidArgumentError, "Huffman code length out of range: #{length}"
          end
        end

        order = (0...symbols.length).to_a
        order.sort_by! { |index| [lengths[index], symbols[index]] }
        sorted_symbols = order.map { |index| symbols[index] }
        sorted_lengths = order.map { |index| lengths[index] }
        build_from_lengths(sorted_symbols, sorted_lengths, maximum_code_bits)
      end

      def from_code_lengths(symbols, lengths)
        if symbols.nil? || lengths.nil? || symbols.empty? || symbols.length != lengths.length
          raise InvalidArgumentError,
                "Huffman symbols and lengths must be non-empty and equal."
        end

        order = (0...symbols.length).to_a
        order.sort_by! { |index| [lengths[index], symbols[index]] }
        sorted_symbols = []
        sorted_lengths = []
        order.each do |original|
          length = lengths[original]
          if length < 1 || length > MAXIMUM_CODE_BITS
            raise InvalidArgumentError, "Invalid Huffman code length: #{length}"
          end

          sorted_symbols << symbols[original]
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
          maximum_length = length if length > maximum_length
        end

        root = Node.new
        symbols.each_index do |index|
          node = root
          code = codes[index]
          length = lengths[index]
          (length - 1).downto(0) do |bit|
            raise InvalidArgumentError, "Huffman table has a prefix conflict." if node.is_leaf?

            one = ((code >> bit) & 1) != 0
            if one
              node.one = Node.new if node.one.nil?
              node = node.one
            else
              node.zero = Node.new if node.zero.nil?
              node = node.zero
            end
          end
          if node.is_leaf? || !node.zero.nil? || !node.one.nil?
            raise InvalidArgumentError, "Huffman table has duplicate codes."
          end

          node.symbol = symbols[index]
        end
        Table.new(symbols, lengths, codes, root, maximum_length)
      end

      def assign_lengths(node, depth, lengths, position_by_symbol)
        return if node.nil?

        if node.node.is_leaf?
          position = position_by_symbol[node.node.symbol]
          raise InvalidStateError, "Missing Huffman symbol position." if position.nil?

          lengths[position] = [1, depth].max
          return
        end
        assign_lengths(node.zero, depth + 1, lengths, position_by_symbol)
        assign_lengths(node.one, depth + 1, lengths, position_by_symbol)
      end
    end
  end

  CanonicalHuffmanTable = CanonicalHuffman::Table unless const_defined?(:CanonicalHuffmanTable, false)
end
