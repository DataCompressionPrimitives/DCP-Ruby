# frozen_string_literal: true

require_relative "base"

module DCP
  class TunstallCodec
    include ByteCodec
    include BufferingBitStreamCodec

    PADDING_SYMBOL = 0
    MAXIMUM_TREE_DEPTH = 1024

    class Node
      attr_reader :symbol, :children, :probability, :sequence
      attr_accessor :code_index

      def initialize(symbol, children, probability, sequence)
        @symbol = symbol
        @children = children
        @probability = probability
        @sequence = sequence
        @code_index = -1
      end

      def is_leaf?
        @children.nil?
      end
      alias leaf? is_leaf?
    end

    attr_reader :code_bits

    def initialize(code_bits: 8)
      if code_bits < 1 || code_bits > 16
        raise InvalidArgumentError, "Code width must be in range 1-16. Width: #{code_bits}"
      end

      @code_bits = code_bits
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Tunstall")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      frequencies = Array.new(Constants::SYMBOL_COUNT, 0)
      data.each_byte { |symbol| frequencies[symbol & 0xFF] += 1 }
      frequencies[PADDING_SYMBOL] = 1 if frequencies[PADDING_SYMBOL].zero?

      alphabet = []
      total_frequency = 0
      Constants::SYMBOL_COUNT.times do |symbol|
        next unless frequencies[symbol] > 0

        alphabet << symbol
        total_frequency += frequencies[symbol]
      end
      alphabet_size = alphabet.length
      maximum_leaves = 1 << @code_bits
      if alphabet_size > maximum_leaves
        raise InvalidArgumentError,
              "Alphabet size #{alphabet_size} exceeds codeword capacity #{maximum_leaves}. " \
              "codeBits: #{@code_bits}"
      end
      symbol_probabilities = alphabet.map do |symbol|
        frequencies[symbol].to_f / total_frequency
      end

      sequence = 0
      root_children = []
      leaf_queue = StatisticalMinHeap.new do |first, second|
        (second.probability <=> first.probability).nonzero? ||
          (first.sequence <=> second.sequence)
      end
      alphabet_size.times do |index|
        leaf = Node.new(alphabet[index], nil, symbol_probabilities[index], sequence)
        sequence += 1
        root_children << leaf
        leaf_queue.push(leaf)
      end
      root = Node.new(-1, root_children, 1.0, sequence)
      sequence += 1
      leaf_count = alphabet_size
      while alphabet_size > 1 && !leaf_queue.empty?
        best_leaf = leaf_queue.peek
        break if best_leaf.probability <= 0.0
        break if leaf_count + (alphabet_size - 1) > maximum_leaves

        leaf_queue.pop
        new_children = []
        base_probability = best_leaf.probability
        alphabet_size.times do |index|
          child = Node.new(
            alphabet[index],
            nil,
            base_probability * symbol_probabilities[index],
            sequence
          )
          sequence += 1
          new_children << child
          leaf_queue.push(child)
        end
        expanded = Node.new(-1, new_children, best_leaf.probability, best_leaf.sequence)
        replace_child(root, best_leaf, expanded)
        leaf_count += alphabet_size - 1
      end

      leaves = []
      assign_codes(root, leaves)

      BitStreamCodecSupport.write_unsigned(output, @code_bits, 8)
      BitStreamCodecSupport.write_unsigned(output, alphabet_size, 16)
      alphabet.each { |symbol| BitStreamCodecSupport.write_unsigned(output, symbol, 8) }
      write_tree(output, root, 0)

      current_node = root
      data.each_byte do |value|
        symbol = value & 0xFF
        current_node = find_child(current_node, symbol, alphabet)
        if current_node.nil?
          raise InvalidArgumentError,
                "Symbol cannot be encoded by Tunstall tree. Symbol: #{symbol}"
        end
        next unless current_node.is_leaf?

        BitStreamCodecSupport.write_unsigned(output, current_node.code_index, @code_bits)
        current_node = root
      end
      unless current_node.equal?(root)
        until current_node.is_leaf?
          padded_child = find_child(current_node, PADDING_SYMBOL, alphabet)
          if padded_child.nil?
            raise InvalidArgumentError, "Unable to pad partial Tunstall phrase."
          end

          current_node = padded_child
        end
        BitStreamCodecSupport.write_unsigned(output, current_node.code_index, @code_bits)
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Tunstall")
      return nil if length.zero?

      stream_code_bits = BitStreamCodecSupport.read_unsigned(input, 8)
      if stream_code_bits < 1 || stream_code_bits > 16
        raise InvalidArgumentError, "Code width out of range. Width: #{stream_code_bits}"
      end
      alphabet_size = BitStreamCodecSupport.read_unsigned(input, 16)
      if alphabet_size < 1 || alphabet_size > 256
        raise InvalidArgumentError, "Alphabet size out of range. Size: #{alphabet_size}"
      end
      alphabet = Array.new(alphabet_size)
      alphabet_size.times do |index|
        alphabet[index] = BitStreamCodecSupport.read_unsigned(input, 8)
      end
      root = read_tree(input, alphabet_size, 0)
      leaf_phrases = []
      next_code = collect_phrases(root, alphabet, [], leaf_phrases)
      if next_code > (1 << stream_code_bits)
        raise InvalidArgumentError, "Tunstall dictionary exceeds code capacity."
      end

      decoded_count = 0
      while decoded_count < length
        code_index = BitStreamCodecSupport.read_unsigned(input, stream_code_bits)
        if code_index.negative? || code_index >= leaf_phrases.length
          raise InvalidArgumentError, "Tunstall code index out of range. Index: #{code_index}"
        end
        phrase = leaf_phrases[code_index]
        phrase.each_byte do |symbol|
          break if decoded_count >= length

          output.write_byte(symbol)
          decoded_count += 1
        end
      end
      nil
    end

    private

    def replace_child(node, old_child, new_child)
      return if node.children.nil?

      children = node.children
      children.each_index do |index|
        if children[index].equal?(old_child)
          children[index] = new_child
          return
        end
        replace_child(children[index], old_child, new_child)
      end
    end

    def find_child(node, symbol, alphabet)
      return nil if node.nil? || node.children.nil?

      index = alphabet.index(symbol)
      return nil if index.nil?

      node.children[index]
    end

    def assign_codes(node, leaves)
      if node.is_leaf?
        node.code_index = leaves.length
        leaves << node
        return
      end
      node.children.each { |child| assign_codes(child, leaves) }
    end

    def write_tree(output, node, depth)
      raise InvalidArgumentError, "Tunstall tree is too deep." if depth > MAXIMUM_TREE_DEPTH

      if node.is_leaf?
        output.write_bit(Bit::FALSE)
        BitStreamCodecSupport.write_unsigned(output, node.symbol, 8)
        return
      end
      output.write_bit(Bit::TRUE)
      node.children.each { |child| write_tree(output, child, depth + 1) }
    end

    def read_tree(input, alphabet_size, depth)
      raise InvalidArgumentError, "Tunstall tree is too deep." if depth > MAXIMUM_TREE_DEPTH

      if input.read_bit.true?
        children = Array.new(alphabet_size) do
          read_tree(input, alphabet_size, depth + 1)
        end
        Node.new(-1, children, 0.0, 0)
      else
        symbol = BitStreamCodecSupport.read_unsigned(input, 8)
        Node.new(symbol, nil, 0.0, 0)
      end
    end

    def collect_phrases(node, alphabet, current_phrase, leaf_phrases)
      if node.is_leaf?
        leaf_phrases << current_phrase.pack("C*")
        return 1
      end
      count = 0
      node.children.each_index do |index|
        current_phrase.push(alphabet[index])
        count += collect_phrases(node.children[index], alphabet, current_phrase, leaf_phrases)
        current_phrase.pop
      end
      count
    end
  end
end
