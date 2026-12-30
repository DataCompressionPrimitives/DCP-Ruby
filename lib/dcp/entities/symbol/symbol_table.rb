# frozen_string_literal: true

module DCP
  # Maps strings to dense numeric codes while tracking occurrence counts.
  class SymbolTable
    include Enumerable

    MAXIMUM_COUNT = (1 << 31) - 1
    MAXIMUM_CODE = 0x7FFFFFFF

    def initialize
      @code_by_symbol = {}
      @symbol_by_code = []
      @occurrences = []
    end

    def self.read_from(bit_input_stream)
      count = UnsignedInteger.read_from(bit_input_stream, 32).value
      if count.negative? || count > MAXIMUM_COUNT
        raise InvalidArgumentError, "Symbol count out of range: #{count}"
      end

      table = new
      count.times do
        byte_length = UnsignedInteger.read_from(bit_input_stream, 32).value
        if byte_length.negative? || byte_length > MAXIMUM_COUNT
          raise InvalidArgumentError,
                "Symbol byte length out of range: #{byte_length}"
        end
        bytes = String.new(encoding: Encoding::BINARY)
        byte_length.times do
          bytes << UnsignedInteger.read_from(bit_input_stream, 8).value.chr(Encoding::BINARY)
        end
        occurrence_value = BigUnsignedInteger.read_from(bit_input_stream, 64).value
        occurrence_count = BitUtil.to_signed_64(occurrence_value)
        symbol = bytes.force_encoding(Encoding::UTF_8).scrub
        code = table.add(symbol)
        table.send(:set_occurrences, code, occurrence_count)
      end
      table
    end

    def add(symbol)
      raise InvalidArgumentError, "Symbol must not be null." if symbol.nil?

      code = @code_by_symbol[symbol]
      if code.nil?
        code = @symbol_by_code.length
        if code > MAXIMUM_CODE
          raise InvalidArgumentError, "Symbol table capacity exceeded."
        end

        @code_by_symbol[symbol] = code
        @symbol_by_code << symbol
        @occurrences << 0
      end
      @occurrences[code] += 1
      code
    end

    def get_code(symbol)
      return nil if symbol.nil?

      @code_by_symbol[symbol]
    end

    def get_symbol(code)
      @symbol_by_code[validate_code(code)]
    end
    alias [] get_symbol

    def get_occurrences(code)
      @occurrences[validate_code(code)]
    end

    def size
      @symbol_by_code.length
    end
    alias length size

    def empty?
      size.zero?
    end

    def symbols
      @symbol_by_code.dup
    end

    def include?(symbol)
      symbol.is_a?(String) && @code_by_symbol.key?(symbol)
    end

    def each
      return to_enum(:each) unless block_given?

      @symbol_by_code.each { |symbol| yield symbol }
      self
    end

    def write_to(bit_output_stream)
      raise InvalidArgumentError, "BitOutputStream must not be null." if bit_output_stream.nil?

      UnsignedInteger.new(@symbol_by_code.length, 32).write_to(bit_output_stream)
      @symbol_by_code.each_with_index do |symbol, code|
        encoded = symbol.encode(Encoding::UTF_8).b
        UnsignedInteger.new(encoded.bytesize, 32).write_to(bit_output_stream)
        encoded.each_byte do |byte|
          UnsignedInteger.new(byte, 8).write_to(bit_output_stream)
        end
        BigUnsignedInteger.new(@occurrences[code], 64).write_to(bit_output_stream)
      end
      nil
    end

    def inspect
      "#<DCP::SymbolTable symbols=#{symbols.inspect}>"
    end

    private

    def validate_code(code)
      unless code.is_a?(Integer) && code >= 0 && code < @symbol_by_code.length
        raise IndexOutOfBoundsError, "Symbol code out of range: #{code}"
      end

      code
    end

    def set_occurrences(code, occurrence_count)
      @occurrences[code] = occurrence_count
    end
  end
end
