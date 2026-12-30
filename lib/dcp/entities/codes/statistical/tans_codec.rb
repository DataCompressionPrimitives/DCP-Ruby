# frozen_string_literal: true

require_relative "base"

module DCP
  module SpreadMode
    FAST = :fast
    CONTIGUOUS = :contiguous

    module_function

    def normalize(value)
      case value
      when :fast, "fast", "FAST", 0 then FAST
      when :contiguous, "contiguous", "CONTIGUOUS", 1 then CONTIGUOUS
      else
        raise InvalidArgumentError, "Invalid spread mode: #{value.inspect}"
      end
    end
  end

  TansSpreadMode = SpreadMode

  class TansCodec
    include ByteCodec
    include BufferingBitStreamCodec

    SpreadMode = DCP::SpreadMode
    FAST = SpreadMode::FAST
    CONTIGUOUS = SpreadMode::CONTIGUOUS

    TABLE_LOG = AnsFrequencyTable::SCALE_BITS
    TABLE_SIZE = 1 << TABLE_LOG
    TABLE_MASK = TABLE_SIZE - 1
    BYTE_MASK = 0xFF

    DecodeTable = Struct.new(:symbol, :bits, :base)
    EncodeEntry = Struct.new(:base, :bits, :state)
    EncodeTable = Struct.new(:entries)
    BitGroup = Struct.new(:value, :bits)

    attr_reader :spread_mode

    def initialize(spread_mode: SpreadMode::FAST)
      if spread_mode.nil?
        raise InvalidArgumentError, "Spread mode must not be null."
      end

      @spread_mode = SpreadMode.normalize(spread_mode)
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "tANS")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      counts = Array.new(Constants::SYMBOL_COUNT, 0)
      data.each_byte { |value| counts[value & BYTE_MASK] += 1 }
      frequencies = AnsFrequencyTable.normalize(counts, data.bytesize)
      present_symbols = (0...Constants::SYMBOL_COUNT).select { |symbol| frequencies[symbol] > 0 }
      write_frequency_table(output, frequencies, present_symbols)
      symbol_table = build_symbol_table(frequencies, @spread_mode)
      decode_table = build_decode_table(frequencies, symbol_table)
      encode_table = build_encode_table(decode_table)
      state = 0
      groups = []
      bytes = data.bytes
      (bytes.length - 1).downto(0) do |index|
        symbol = bytes[index] & BYTE_MASK
        entry = find_encode_entry(encode_table.entries[symbol], state)
        groups << BitGroup.new(state - entry.base, entry.bits)
        state = entry.state
      end
      BitStreamCodecSupport.write_fixed_width(output, state, TABLE_LOG)
      groups.reverse_each do |group|
        BitStreamCodecSupport.write_fixed_width(output, group.value, group.bits)
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "tANS")
      return nil if length.zero?

      present_count = ((input.read_byte & BYTE_MASK) << 8) | (input.read_byte & BYTE_MASK)
      if present_count < 1 || present_count > 256
        raise InvalidArgumentError,
              "Frequency symbol count out of range. Count: #{present_count}"
      end
      frequencies = Array.new(Constants::SYMBOL_COUNT, 0)
      seen = Array.new(Constants::SYMBOL_COUNT, false)
      present_count.times do
        symbol = input.read_byte & BYTE_MASK
        frequency = ((input.read_byte & BYTE_MASK) << 8) | (input.read_byte & BYTE_MASK)
        if frequency < 1 || frequency > TABLE_SIZE
          raise InvalidArgumentError,
                "Frequency out of range for symbol #{symbol}: #{frequency}"
        end
        if seen[symbol]
          raise InvalidArgumentError, "Duplicate symbol in tANS frequency table: #{symbol}"
        end

        seen[symbol] = true
        frequencies[symbol] = frequency
      end
      total = frequencies.sum
      if total != TABLE_SIZE
        raise InvalidArgumentError, "Serialized tANS frequency table is invalid."
      end

      symbol_table = build_symbol_table(frequencies, @spread_mode)
      table = build_decode_table(frequencies, symbol_table)
      initial_state = BitStreamCodecSupport.read_fixed_width(input, TABLE_LOG)
      if initial_state.negative? || initial_state >= TABLE_SIZE
        raise InvalidArgumentError, "tANS initial state is out of range."
      end
      state = initial_state
      length.times do
        symbol = table.symbol[state]
        output.write_byte(symbol)
        bits = table.bits[state]
        bits_value = BitStreamCodecSupport.read_fixed_width(input, bits)
        state = table.base[state] + bits_value
        if state.negative? || state >= TABLE_SIZE
          raise InvalidArgumentError, "tANS transition state is out of range."
        end
      end
      nil
    end

    private

    def write_frequency_table(output, frequencies, present_symbols)
      output.write_byte((present_symbols.length >> 8) & BYTE_MASK)
      output.write_byte(present_symbols.length & BYTE_MASK)
      present_symbols.each do |symbol|
        output.write_byte(symbol & BYTE_MASK)
        output.write_byte((frequencies[symbol] >> 8) & BYTE_MASK)
        output.write_byte(frequencies[symbol] & BYTE_MASK)
      end
    end

    def build_symbol_table(frequencies, mode)
      table = Array.new(TABLE_SIZE, 0)
      if mode == SpreadMode::CONTIGUOUS
        position = 0
        frequencies.each_with_index do |frequency, symbol|
          frequency.times do
            table[position] = symbol
            position += 1
          end
        end
        return table
      end

      position = 0
      step = (TABLE_SIZE >> 1) + (TABLE_SIZE >> 3) + 3
      frequencies.each_with_index do |frequency, symbol|
        frequency.times do
          table[position] = symbol
          position = (position + step) & TABLE_MASK
        end
      end
      table
    end

    def build_decode_table(frequencies, symbol_table)
      next_state = frequencies.dup
      symbols = Array.new(TABLE_SIZE, 0)
      bits = Array.new(TABLE_SIZE, 0)
      base = Array.new(TABLE_SIZE, 0)
      TABLE_SIZE.times do |state|
        current_symbol = symbol_table[state]
        next_value = next_state[current_symbol]
        next_state[current_symbol] += 1
        if next_value <= 0 || next_value > ((TABLE_SIZE << 1) - 1)
          raise InvalidStateError, "Invalid tANS transition construction."
        end

        bits_count = TABLE_LOG - (next_value.bit_length - 1)
        if bits_count.negative? || bits_count > TABLE_LOG
          raise InvalidStateError, "Invalid tANS bit count."
        end

        new_base = (next_value << bits_count) - TABLE_SIZE
        if new_base.negative? || new_base + (1 << bits_count) > TABLE_SIZE
          raise InvalidStateError, "Invalid tANS decode range."
        end

        symbols[state] = current_symbol
        bits[state] = bits_count
        base[state] = new_base
      end
      DecodeTable.new(symbols, bits, base)
    end

    def build_encode_table(decode_table)
      entries = Array.new(Constants::SYMBOL_COUNT) { [] }
      TABLE_SIZE.times do |state|
        entries[decode_table.symbol[state]] <<
          EncodeEntry.new(decode_table.base[state], decode_table.bits[state], state)
      end
      entries.each do |bucket|
        bucket.sort_by!(&:base)
        expected = 0
        bucket.each do |entry|
          if entry.base != expected
            raise InvalidStateError,
                  "tANS encode ranges do not partition the state table."
          end
          expected += 1 << entry.bits
        end
      end
      EncodeTable.new(entries)
    end

    def find_encode_entry(entries, state)
      raise InvalidArgumentError, "Symbol is absent from tANS table." if entries.empty?

      low = 0
      high = entries.length - 1
      while low <= high
        middle = (low + high) / 2
        entry = entries[middle]
        if state < entry.base
          high = middle - 1
        elsif state >= entry.base + (1 << entry.bits)
          low = middle + 1
        else
          return entry
        end
      end
      raise InvalidArgumentError,
            "tANS encode state is not covered by the symbol table."
    end
  end
end
