# frozen_string_literal: true

require_relative "base"

module DCP
  module AnsCodecSupport
    RANS_L = 1 << 23
    SCALE_BITS = AnsFrequencyTable::SCALE_BITS
    TOTAL_FREQUENCY = AnsFrequencyTable::TOTAL_FREQUENCY

    module_function

    def build_tables(data)
      counts = Array.new(Constants::SYMBOL_COUNT, 0)
      data.each_byte { |value| counts[value & 0xFF] += 1 }
      frequencies = AnsFrequencyTable.normalize(counts, data.bytesize)
      cumulative = Array.new(Constants::SYMBOL_COUNT, 0)
      present_symbols = []
      cumulative_sum = 0
      Constants::SYMBOL_COUNT.times do |symbol|
        cumulative[symbol] = cumulative_sum
        present_symbols << symbol if frequencies[symbol] > 0
        cumulative_sum += frequencies[symbol]
      end
      if cumulative_sum != TOTAL_FREQUENCY
        raise InvalidStateError, "ANS frequency table does not sum to total."
      end

      [frequencies, cumulative, present_symbols]
    end

    def write_header(output, frequencies, present_symbols)
      output.write_byte((present_symbols.length >> 8) & 0xFF)
      output.write_byte(present_symbols.length & 0xFF)
      present_symbols.each do |symbol|
        output.write_byte(symbol & 0xFF)
        output.write_byte((frequencies[symbol] >> 8) & 0xFF)
        output.write_byte(frequencies[symbol] & 0xFF)
      end
      nil
    end

    def read_header(input)
      present_count = ((input.read_byte & 0xFF) << 8) | (input.read_byte & 0xFF)
      if present_count < 1 || present_count > 256
        raise InvalidArgumentError,
              "Frequency symbol count out of range. Count: #{present_count}"
      end
      frequencies = Array.new(Constants::SYMBOL_COUNT, 0)
      present_count.times do
        symbol = input.read_byte & 0xFF
        frequency = ((input.read_byte & 0xFF) << 8) | (input.read_byte & 0xFF)
        if frequency < 1 || frequency > TOTAL_FREQUENCY
          raise InvalidArgumentError,
                "Frequency out of range for symbol #{symbol}: #{frequency}"
        end
        frequencies[symbol] = frequency
      end
      cumulative = Array.new(Constants::SYMBOL_COUNT, 0)
      cumulative_sum = 0
      Constants::SYMBOL_COUNT.times do |symbol|
        cumulative[symbol] = cumulative_sum
        cumulative_sum += frequencies[symbol]
      end
      if cumulative_sum != TOTAL_FREQUENCY
        raise InvalidArgumentError, "Serialized frequency table is invalid."
      end
      [frequencies, cumulative]
    end
  end

  class AnsCodec
    include ByteCodec
    include BufferingBitStreamCodec

    RANS_L = AnsCodecSupport::RANS_L
    SCALE_BITS = AnsCodecSupport::SCALE_BITS
    TOTAL_FREQUENCY = AnsCodecSupport::TOTAL_FREQUENCY

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "ANS")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      frequencies, cumulative, present_symbols = AnsCodecSupport.build_tables(data)
      AnsCodecSupport.write_header(output, frequencies, present_symbols)
      state = RANS_L
      emitted = []
      (data.bytesize - 1).downto(0) do |index|
        symbol = data.getbyte(index)
        frequency = frequencies[symbol]
        cumulative_frequency = cumulative[symbol]
        maximum_state = ((RANS_L >> SCALE_BITS) << 8) * frequency
        while state >= maximum_state
          emitted << (state & 0xFF)
          state >>= 8
        end
        state = ((state / frequency) << SCALE_BITS) +
                (state % frequency) +
                cumulative_frequency
      end
      [24, 16, 8, 0].each { |shift| output.write_byte((state >> shift) & 0xFF) }
      emitted.reverse_each { |value| output.write_byte(value & 0xFF) }
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "ANS")
      return nil if length.zero?

      frequencies, cumulative = AnsCodecSupport.read_header(input)
      state = 0
      4.times { state = (state << 8) | (input.read_byte & 0xFF) }
      if state < RANS_L
        raise InvalidArgumentError, "ANS initial state is invalid."
      end
      length.times do
        slot = state & (TOTAL_FREQUENCY - 1)
        symbol = 0
        while symbol < Constants::SYMBOL_COUNT &&
              slot >= cumulative[symbol] + frequencies[symbol]
          symbol += 1
        end
        if symbol >= Constants::SYMBOL_COUNT || frequencies[symbol].zero?
          raise InvalidArgumentError, "ANS slot has no symbol. Slot: #{slot}"
        end
        output.write_byte(symbol)
        state = (frequencies[symbol] * (state >> SCALE_BITS)) +
                (slot - cumulative[symbol])
        while state < RANS_L
          state = (state << 8) | (input.read_byte & 0xFF)
        end
      end
      nil
    end
  end

  RANS_L = AnsCodec::RANS_L unless const_defined?(:RANS_L, false)
end
