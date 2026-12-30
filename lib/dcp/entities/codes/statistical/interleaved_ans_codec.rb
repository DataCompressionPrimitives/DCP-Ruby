# frozen_string_literal: true

require_relative "base"
require_relative "ans_codec"

module DCP
  class InterleavedAnsCodec
    include ByteCodec
    include BufferingBitStreamCodec

    MAXIMUM_LANES = 8
    SCALE_BITS = AnsCodec::SCALE_BITS
    TOTAL_FREQUENCY = AnsCodec::TOTAL_FREQUENCY

    attr_reader :lanes

    def initialize(lanes: 2)
      if lanes < 1 || lanes > MAXIMUM_LANES
        raise InvalidArgumentError, "ANS lanes must be in range 1-#{MAXIMUM_LANES}"
      end

      @lanes = lanes
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Interleaved ANS")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      frequencies, cumulative, present_symbols = AnsCodecSupport.build_tables(data)
      AnsCodecSupport.write_header(output, frequencies, present_symbols)
      states = Array.new(@lanes, AnsCodec::RANS_L)
      emitted = []
      (data.bytesize - 1).downto(0) do |index|
        lane = index % @lanes
        symbol = data.getbyte(index)
        frequency = frequencies[symbol]
        cumulative_frequency = cumulative[symbol]
        maximum_state = ((AnsCodec::RANS_L >> SCALE_BITS) << 8) * frequency
        state = states[lane]
        while state >= maximum_state
          emitted << (state & 0xFF)
          state >>= 8
        end
        state = ((state / frequency) << SCALE_BITS) +
                (state % frequency) +
                cumulative_frequency
        states[lane] = state
      end
      @lanes.times do |lane|
        state = states[lane]
        [24, 16, 8, 0].each { |shift| output.write_byte((state >> shift) & 0xFF) }
      end
      emitted.reverse_each { |value| output.write_byte(value & 0xFF) }
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Interleaved ANS")
      return nil if length.zero?

      frequencies, cumulative = AnsCodecSupport.read_header(input)
      states = []
      @lanes.times do
        state = 0
        4.times { state = (state << 8) | (input.read_byte & 0xFF) }
        if state < AnsCodec::RANS_L
          raise InvalidArgumentError, "ANS initial state is invalid."
        end
        states << state
      end
      length.times do |index|
        lane = index % @lanes
        state = states[lane]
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
        while state < AnsCodec::RANS_L
          state = (state << 8) | (input.read_byte & 0xFF)
        end
        states[lane] = state
      end
      nil
    end
  end
end
