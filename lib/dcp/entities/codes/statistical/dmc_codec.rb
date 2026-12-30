# frozen_string_literal: true

require_relative "base"

module DCP
  class DmcCodec
    include ByteCodec

    CLONE_THRESHOLD = 1 << 9
    MAXIMUM_STATES = 1 << 16

    class State
      attr_accessor :zero_count, :one_count, :next_zero, :next_one

      def initialize(zero_count = 1, one_count = 1, next_zero = 0, next_one = 0)
        @zero_count = zero_count
        @one_count = one_count
        @next_zero = next_zero
        @next_one = next_one
      end
    end

    class Model
      attr_reader :states, :current_state, :total_states, :last_bit

      def initialize
        @states = [State.new]
        @current_state = 0
        @total_states = 1
        @last_bit = 0
      end

      def current
        @states[@current_state]
      end

      def after_bit(bit)
        state = @states[@current_state]
        if bit.zero?
          state.zero_count += 1
        else
          state.one_count += 1
        end
        previous_state = @current_state
        next_state_index = bit.zero? ? state.next_zero : state.next_one
        @current_state = next_state_index
        next_state = @states[@current_state]
        if next_state.zero_count + next_state.one_count >= CLONE_THRESHOLD
          if @total_states < MAXIMUM_STATES
            clone = State.new(
              [1, next_state.zero_count / 2].max,
              [1, next_state.one_count / 2].max,
              next_state.next_zero,
              next_state.next_one
            )
            next_state.zero_count = [1, next_state.zero_count - clone.zero_count].max
            next_state.one_count = [1, next_state.one_count - clone.one_count].max
            @states << clone
            clone_index = @states.length - 1
            @total_states += 1
            if bit.zero?
              @states[previous_state].next_zero = clone_index
            else
              @states[previous_state].next_one = clone_index
            end
            @current_state = clone_index
          else
            next_state.zero_count = (next_state.zero_count + 1) >> 1
            next_state.one_count = (next_state.one_count + 1) >> 1
          end
        end
        @last_bit = bit
      end
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "DMC")
      return nil if length.zero?

      model = Model.new
      encoder = ArithmeticCodingEngine::Encoder.new(output)
      length.times do
        input_byte = input.read_byte & 0xFF
        7.downto(0) do |bit_index|
          bit = (input_byte >> bit_index) & 1
          state = model.current
          zero_count = state.zero_count
          total = state.zero_count + state.one_count
          if bit.zero?
            encoder.encode(0, zero_count, total)
          else
            encoder.encode(zero_count, total, total)
          end
          model.after_bit(bit)
        end
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, 32)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "DMC")
      return nil if length.zero?

      model = Model.new
      decoder = ArithmeticCodingEngine::Decoder.new(input)
      length.times do
        value = 0
        7.downto(0) do |_bit_index|
          state = model.current
          zero_count = state.zero_count
          total = state.zero_count + state.one_count
          symbol_value = decoder.value(total)
          if symbol_value < zero_count
            bit = 0
            decoder.update(0, zero_count, total)
          else
            bit = 1
            decoder.update(zero_count, total, total)
          end
          model.after_bit(bit)
          value = (value << 1) | bit
        end
        output.write_byte(value)
      end
      nil
    end
  end
end
