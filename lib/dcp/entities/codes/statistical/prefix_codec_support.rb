# frozen_string_literal: true

require_relative "base"

module DCP
  class PrefixCodecSupport
    MAXIMUM_TREE_DEPTH = Constants::SYMBOL_COUNT

    class Node
      attr_reader :symbol, :weight, :min_symbol, :left, :right

      def initialize(symbol, weight, min_symbol, left = nil, right = nil)
        @symbol = symbol
        @weight = weight
        @min_symbol = min_symbol
        @left = left
        @right = right
      end

      def self.leaf(symbol, weight)
        new(symbol, weight, symbol, nil, nil)
      end

      def self.internal(left, right)
        if left.nil? || right.nil?
          raise InvalidArgumentError, "Prefix node children must not be null."
        end

        new(-1, left.weight + right.weight, [left.min_symbol, right.min_symbol].min, left, right)
      end

      def is_leaf?
        @left.nil? && @right.nil?
      end
      alias leaf? is_leaf?

      def is_leaf
        is_leaf?
      end

      def ==(other)
        other.is_a?(Node) &&
          @symbol == other.symbol &&
          @weight == other.weight &&
          @min_symbol == other.min_symbol &&
          @left == other.left &&
          @right == other.right
      end
      alias eql? ==

      def hash
        [@symbol, @weight, @min_symbol, @left, @right].hash
      end
    end

    class << self
      def encode_payload(output, data, root)
        raise InvalidArgumentError, "Input must not be null." if data.nil?
        raise InvalidArgumentError, "Output must not be null." if output.nil?

        bytes = data.is_a?(String) ? data.bytes : data.to_a
        return nil if bytes.empty?
        raise InvalidArgumentError, "Tree must not be null for non-empty input." if root.nil?

        write_tree(output, root, 0)
        code_paths = build_code_paths(root)
        bytes.each do |symbol|
          symbol &= 0xFF
          code_path = code_paths[symbol]
          if code_path.nil?
            raise InvalidArgumentError, "Symbol not present in code table. Symbol: #{symbol}"
          end

          code_path.each_char do |character|
            output.write_bit(character == "1" ? Bit::TRUE : Bit::FALSE)
          end
        end
        nil
      end

      def decode_payload(input, output, length)
        raise InvalidArgumentError, "Input must not be null." if input.nil?
        raise InvalidArgumentError, "Output must not be null." if output.nil?

        return nil if length.zero?

        root = read_tree(input, 0)
        length.times { output.write_byte(decode_symbol(input, root)) }
        nil
      end

      def build_tree_from_frequencies(frequencies)
        queue = StatisticalMinHeap.new do |first, second|
          (first.weight <=> second.weight).nonzero? || (first.min_symbol <=> second.min_symbol)
        end
        frequencies.each_with_index do |weight, symbol|
          queue.push(Node.leaf(symbol, weight)) if weight > 0
        end
        while queue.size > 1
          first = queue.pop
          second = queue.pop
          queue.push(Node.internal(first, second))
        end
        queue.empty? ? nil : queue.peek
      end

      private

      def write_tree(output, node, depth)
        raise InvalidArgumentError, "Prefix tree is too deep." if depth > MAXIMUM_TREE_DEPTH

        if node.is_leaf?
          output.write_bit(Bit::FALSE)
          BitStreamCodecSupport.write_unsigned(output, node.symbol, 8)
          return nil
        end
        if node.left.nil? || node.right.nil?
          raise InvalidArgumentError, "Malformed prefix tree."
        end

        output.write_bit(Bit::TRUE)
        write_tree(output, node.left, depth + 1)
        write_tree(output, node.right, depth + 1)
        nil
      end

      def read_tree(input, depth)
        raise InvalidArgumentError, "Prefix tree is too deep." if depth > MAXIMUM_TREE_DEPTH

        if input.read_bit.true?
          left = read_tree(input, depth + 1)
          right = read_tree(input, depth + 1)
          Node.internal(left, right)
        else
          symbol = BitStreamCodecSupport.read_unsigned(input, 8)
          Node.leaf(symbol, 0)
        end
      end

      def build_code_paths(root)
        code_paths = Array.new(Constants::SYMBOL_COUNT, nil)
        fill_code_paths(root, +"", code_paths)
        code_paths
      end

      def fill_code_paths(node, prefix, code_paths)
        if node.is_leaf?
          if node.symbol.negative? || node.symbol > Constants::MAXIMUM_SYMBOL_VALUE
            raise InvalidArgumentError, "Symbol out of range. Symbol: #{node.symbol}"
          end

          code_paths[node.symbol] = prefix
          return nil
        end
        if node.left.nil? || node.right.nil?
          raise InvalidArgumentError, "Malformed prefix tree."
        end

        fill_code_paths(node.left, prefix + "0", code_paths)
        fill_code_paths(node.right, prefix + "1", code_paths)
        nil
      end

      def decode_symbol(input, root)
        node = root
        until node.is_leaf?
          node = input.read_bit.true? ? node.right : node.left
          raise InvalidArgumentError, "Invalid prefix code in stream." if node.nil?
        end
        node.symbol
      end
    end
  end

  PrefixNode = PrefixCodecSupport::Node unless const_defined?(:PrefixNode, false)
  Node = PrefixNode unless const_defined?(:Node, false)
end
