# frozen_string_literal: true

require "dcp"
require_relative "support"

module DCP
  module Examples
    class DNASymbol < DCP::SymbolValue
      KEYS_BY_BASE = { "A" => 0, "C" => 1, "G" => 2, "T" => 3 }.freeze
      private_constant :KEYS_BY_BASE

      attr_reader :base

      def initialize(base, key)
        super(0)
        @base = base
        @key = key
      end

      def key
        @key
      end

      def self.alphabet
        SYMBOLS
      end

      def self.from_index(index)
        from_key(index)
      end

      def self.from_key(key)
        case key
        when 0 then A
        when 1 then C
        when 2 then G
        when 3 then T
        else raise InvalidArgumentError, "Unknown DNA symbol key: #{key}"
        end
      end

      def self.from_base(base)
        SYMBOLS.intern(base)
      end

      def self.read_from(bit_input_stream)
        key = UnsignedInteger.read_from(bit_input_stream, 2).value
        from_key(key)
      end

      def self.create(base)
        key = KEYS_BY_BASE[base]
        raise InvalidArgumentError, "Unknown DNA base: #{base}" if key.nil?

        new(base, key)
      end

      SYMBOLS = DCP::SymbolMultiton.new(->(base) { create(base) })
      private_constant :SYMBOLS

      A = SYMBOLS.intern("A")
      C = SYMBOLS.intern("C")
      G = SYMBOLS.intern("G")
      T = SYMBOLS.intern("T")

      private_class_method :new, :create

      def write_to(output_stream)
        UnsignedInteger.new(@key, 2).write_to(output_stream)
        nil
      end

      def to_s
        @base
      end

      def inspect
        "DNASymbol('#{@base}')"
      end
    end

    module DnaCompressionExample
      TP53_FRAGMENT = (
        "CTCAAAAGTCTAGAGCCACCGTCCAGGGAGCAGGTAGCTGCTGGGCTCCGGGGACACTTTGCGTTCGGGC" \
        "TGGGAGCGTGCTTTCCACGACGGTGACACGCTTCCCTGGATTGGCAGCCAGACTGCCTTCCGGGTCACTG" \
        "CCATGGAGGAGCCGCAGTCAGATCCTAGCGTCGAGCCCCCTCTGAGTCAGGAAACATTTTCAGACCTATG" \
        "GAAACTACTTCCTGAAAACAACGTTCTGTCCCCCTTGCCGTCCCAAGCAATGGATGATTTGATGCTGTCC" \
        "CCGGACGATATTGAACAATGGTTCACTGAAGACCCAGGTCCAGATGAAGCTCCCAGAATGCCAGAGGCTG" \
        "CTCCCCCCGTGGCCCCTGCACCAGCAGCTCCTACACCGGCGGCCCCTGCACCAGCCCCCTCCTGGCCCCT" \
        "GTCATCTTCTGTCCCTTCCCAGAAAACCTACCAGGGCAGCTACGGTTTCCGTCTGGGCTTCTTGCATTCT" \
        "GGGACAGCCA"
      ).freeze

      DnaCompressionSummary = Struct.new(
        :bases, :encoded_bytes, :round_trip,
        keyword_init: true
      )

      module_function

      def strand(dna)
        raise InvalidArgumentError, "DNA must not be null." if dna.nil?
        raise InvalidArgumentError, "DNA must be a String." unless dna.is_a?(String)

        DNASymbol.alphabet.iterator(dna.each_char).to_a
      end

      def bases(symbols)
        raise InvalidArgumentError, "Symbols must not be null." if symbols.nil?

        symbols.map(&:base).join
      end

      def encode(dna)
        raise InvalidArgumentError, "DNA must not be null." if dna.nil?

        codec = SymbolSequenceCodec.new(->(key) { DNASymbol.from_key(key) })
        output = ByteArrayBitOutputStream.new
        codec.write_to(output, strand(dna))
        output.to_bytes
      end

      def decode(encoded)
        raise InvalidArgumentError, "Encoded data must not be null." if encoded.nil?

        codec = SymbolSequenceCodec.new(->(key) { DNASymbol.from_key(key) })
        bases(codec.read_from(ByteArrayBitInputStream.new(encoded)))
      end

      def run
        encoded = encode(TP53_FRAGMENT)
        decoded = decode(encoded)
        DnaCompressionSummary.new(
          bases: TP53_FRAGMENT.length,
          encoded_bytes: encoded.bytesize,
          round_trip: decoded == TP53_FRAGMENT
        )
      end
    end

    DnaCompressionSummary = DnaCompressionExample::DnaCompressionSummary
  end
end
