# frozen_string_literal: true

require_relative "base"

module DCP
  class PpmCodec
    include ByteCodec

    MAXIMUM_ORDER = 5
    RESCALE_THRESHOLD = 1 << 14
    SYMBOL_COUNT = Constants::SYMBOL_COUNT
    HISTORY_MASK = (1 << (MAXIMUM_ORDER * Constants::BITS_IN_A_BYTE)) - 1

    class Context
      attr_reader :counts, :total, :distinct

      def initialize
        @counts = Array.new(SYMBOL_COUNT, 0)
        @total = 0
        @distinct = 0
      end

      def increment(symbol)
        @distinct += 1 if @counts[symbol].zero?
        @counts[symbol] += 1
        @total += 1
        return unless @total >= RESCALE_THRESHOLD

        @total = 0
        @distinct = 0
        SYMBOL_COUNT.times do |index|
          next unless @counts[index] > 0

          @counts[index] = (@counts[index] + 1) >> 1
          @total += @counts[index]
          @distinct += 1
        end
      end
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "PPM")
      contexts = {}
      encoder = ArithmeticCodingEngine::Encoder.new(output)
      history = 0
      history_length = 0
      length.times do
        symbol = input.read_byte & 0xFF
        found = false
        order = [MAXIMUM_ORDER, history_length].min
        while order >= 0
          context = contexts[context_key(history, order)]
          if context
            escape_weight = context.distinct
            total_weight = context.total + escape_weight
            symbol_count = context.counts[symbol]
            if symbol_count > 0
              cumulative = 0
              candidate = 0
              while candidate < symbol
                cumulative += context.counts[candidate]
                candidate += 1
              end
              encoder.encode(cumulative, cumulative + symbol_count, total_weight)
              found = true
              break
            else
              encoder.encode(context.total, total_weight, total_weight)
            end
          end
          order -= 1
        end
        encoder.encode(symbol, symbol + 1, SYMBOL_COUNT) unless found
        update_contexts(contexts, history, history_length, symbol)
        history = ((history << Constants::BITS_IN_A_BYTE) | symbol) & HISTORY_MASK
        history_length += 1 if history_length < MAXIMUM_ORDER
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, Constants::BITS_IN_AN_INT)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "PPM")
      contexts = {}
      decoder = ArithmeticCodingEngine::Decoder.new(input)
      history = 0
      history_length = 0
      length.times do
        symbol = -1
        order = [MAXIMUM_ORDER, history_length].min
        while order >= 0
          context = contexts[context_key(history, order)]
          if context
            escape_weight = context.distinct
            total_weight = context.total + escape_weight
            value = decoder.value(total_weight)
            if value < context.total
              cumulative = 0
              candidate = 0
              while candidate < SYMBOL_COUNT
                next_value = cumulative + context.counts[candidate]
                if value < next_value
                  symbol = candidate
                  decoder.update(cumulative, next_value, total_weight)
                  break
                end
                cumulative = next_value
                candidate += 1
              end
              raise InvalidArgumentError, "PPM context decoding failed." if symbol < 0

              break
            else
              decoder.update(context.total, total_weight, total_weight)
            end
          end
          order -= 1
        end
        if symbol < 0
          value = decoder.value(SYMBOL_COUNT)
          if value.negative? || value >= SYMBOL_COUNT
            raise InvalidArgumentError, "PPM order -1 value out of range."
          end
          symbol = value.to_i
          decoder.update(symbol, symbol + 1, SYMBOL_COUNT)
        end
        output.write_byte(symbol)
        update_contexts(contexts, history, history_length, symbol)
        history = ((history << Constants::BITS_IN_A_BYTE) | symbol) & HISTORY_MASK
        history_length += 1 if history_length < MAXIMUM_ORDER
      end
      nil
    end

    private

    def context_key(history, order)
      return 0 if order.zero?

      mask = (1 << (order * Constants::BITS_IN_A_BYTE)) - 1
      (order << 56) | (history & mask)
    end

    def update_contexts(contexts, history, history_length, symbol)
      max_order = [MAXIMUM_ORDER, history_length].min
      (0..max_order).each do |order|
        key = context_key(history, order)
        context = contexts[key]
        if context.nil?
          context = Context.new
          contexts[key] = context
        end
        context.increment(symbol)
      end
    end
  end
end
