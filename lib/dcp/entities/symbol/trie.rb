# frozen_string_literal: true

module DCP
  # Generic token trie supporting insertion, lookup, prefix and longest-prefix search.
  class Trie
    class Node
      attr_accessor :children, :terminal, :value

      def initialize
        @children = {}
        @terminal = false
        @value = -1
      end
    end
    private_constant :Node

    def initialize
      @root = Node.new
      @size = 0
    end

    def insert(value, length = nil, code = -1)
      tokens = as_sequence(value)
      actual_length = length.nil? ? tokens.length : length
      unless actual_length.is_a?(Integer) && actual_length >= 0 && actual_length <= tokens.length
        raise InvalidArgumentError, "Invalid sequence length: #{actual_length}"
      end

      node = @root
      actual_length.times do |index|
        token = tokens[index]
        raise InvalidArgumentError, "Trie tokens must not be null." if token.nil?

        child = node.children[token]
        if child.nil?
          child = Node.new
          node.children[token] = child
        end
        node = child
      end
      unless node.terminal
        node.terminal = true
        @size += 1
      end
      node.value = code
      nil
    end

    def contains(value)
      return false if value.nil?

      tokens = as_sequence(value)
      node = find_node(tokens, tokens.length)
      !node.nil? && node.terminal
    end

    def starts_with(prefix)
      return false if prefix.nil?

      tokens = as_sequence(prefix)
      !find_node(tokens, tokens.length).nil?
    end

    def code_for(value, length = nil)
      return -1 if value.nil?

      tokens = as_sequence(value)
      actual_length = length.nil? ? tokens.length : length
      node = find_node(tokens, actual_length)
      node && node.terminal ? node.value : -1
    end

    def longest_prefix_length(input, offset = 0)
      raise InvalidArgumentError, "Invalid input or offset." if input.nil?

      tokens = as_sequence(input)
      if !offset.is_a?(Integer) || offset.negative? || offset > tokens.length
        raise InvalidArgumentError, "Invalid input or offset."
      end

      node = @root
      matched = 0
      while offset + matched < tokens.length
        token = tokens[offset + matched]
        break if token.nil?

        child = node.children[token]
        break if child.nil?

        node = child
        matched += 1
      end
      matched
    end

    def clear
      @root = Node.new
      @size = 0
      nil
    end

    def size
      @size
    end
    alias length size

    def empty?
      @size.zero?
    end

    def include?(value)
      return false if value.nil?

      tokens = as_sequence(value)
      contains(tokens)
    rescue InvalidArgumentError
      false
    end

    def inspect
      "#<DCP::Trie size=#{@size}>"
    end

    private

    def as_sequence(value)
      raise InvalidArgumentError, "Value must not be null." if value.nil?

      if value.is_a?(String)
        value.chars
      elsif value.is_a?(Array)
        value
      elsif value.respond_to?(:to_a)
        value.to_a
      else
        raise InvalidArgumentError, "Value must be a sequence."
      end
    end

    def find_node(tokens, length)
      return nil if !length.is_a?(Integer) || length.negative? || length > tokens.length

      node = @root
      length.times do |index|
        token = tokens[index]
        return nil if token.nil?

        node = node.children[token]
        return nil if node.nil?
      end
      node
    end
  end
end
