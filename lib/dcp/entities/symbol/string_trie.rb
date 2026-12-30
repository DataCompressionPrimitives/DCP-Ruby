# frozen_string_literal: true

require_relative "trie"

module DCP
  # String trie with insertion-ordered word serialization.
  class StringTrie
    include Enumerable

    MAXIMUM_COUNT = (1 << 31) - 1

    def initialize
      @trie = Trie.new
      @words = {}
    end

    def self.read_from(bit_input_stream)
      count = UnsignedInteger.read_from(bit_input_stream, 32).value
      if count.negative? || count > MAXIMUM_COUNT
        raise InvalidArgumentError, "Trie word count out of range: #{count}"
      end

      trie = new
      count.times do
        byte_length = UnsignedInteger.read_from(bit_input_stream, 32).value
        if byte_length.negative? || byte_length > MAXIMUM_COUNT
          raise InvalidArgumentError,
                "Trie word byte length out of range: #{byte_length}"
        end
        bytes = String.new(encoding: Encoding::BINARY)
        byte_length.times do
          bytes << UnsignedInteger.read_from(bit_input_stream, 8).value.chr(Encoding::BINARY)
        end
        trie.insert(bytes.force_encoding(Encoding::UTF_8).scrub)
      end
      trie
    end

    def insert(value)
      raise InvalidArgumentError, "Value must not be null." if value.nil?

      @trie.insert(value)
      @words[value] = true
      nil
    end

    def contains(value)
      return false if value.nil?

      @trie.contains(value)
    end

    def starts_with(prefix)
      return false if prefix.nil?

      @trie.starts_with(prefix)
    end

    def code_for(value, length = nil)
      return -1 if value.nil?

      @trie.code_for(value, length)
    end

    def longest_prefix_length(value, offset = 0)
      @trie.longest_prefix_length(value, offset)
    end

    def clear
      @trie.clear
      @words.clear
      nil
    end

    def size
      @trie.size
    end
    alias length size

    def empty?
      size.zero?
    end

    def words
      @words.keys
    end

    def include?(value)
      value.is_a?(String) && contains(value)
    end

    def each
      return to_enum(:each) unless block_given?

      @words.each_key { |word| yield word }
      self
    end

    def write_to(bit_output_stream)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      UnsignedInteger.new(@words.size, 32).write_to(bit_output_stream)
      @words.each_key do |word|
        encoded = word.encode(Encoding::UTF_8).b
        UnsignedInteger.new(encoded.bytesize, 32).write_to(bit_output_stream)
        encoded.each_byte do |byte|
          UnsignedInteger.new(byte, 8).write_to(bit_output_stream)
        end
      end
      nil
    end

    def inspect
      "#<DCP::StringTrie words=#{words.inspect}>"
    end
  end
end
