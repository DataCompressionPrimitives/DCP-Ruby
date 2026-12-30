# frozen_string_literal: true

require_relative "base"

module DCP
  class NgramCodec
    include ByteCodec

    MAXIMUM_ORDER = 6
    DEFAULT_ORDER = 4
    RESCALE_THRESHOLD = 1 << 14
    SYMBOL_COUNT = Constants::SYMBOL_COUNT

    class Context
      attr_reader :counts, :total

      def initialize
        @counts = Array.new(SYMBOL_COUNT, 0)
        @total = 0
      end

      def increment(symbol)
        @counts[symbol] += 1
        @total += 1
        return unless @total >= RESCALE_THRESHOLD

        @total = 0
        SYMBOL_COUNT.times do |index|
          @counts[index] = (@counts[index] + 1) >> 1
          @total += @counts[index]
        end
      end
    end

    attr_reader :order

    def initialize(order: DEFAULT_ORDER)
      if order < 1 || order > MAXIMUM_ORDER
        raise InvalidArgumentError, "N-gram order must be in range 1-6. Order: #{order}"
      end

      @order = order
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "N-gram")
      BitStreamCodecSupport.write_unsigned(output, @order, Constants::BITS_IN_A_BYTE)
      contexts = {}
      encoder = ArithmeticCodingEngine::Encoder.new(output)
      history_mask = (1 << (MAXIMUM_ORDER * Constants::BITS_IN_A_BYTE)) - 1
      history = 0
      history_length = 0
      length.times do
        symbol = input.read_byte & 0xFF
        key = context_key(history, history_length, @order)
        context = contexts[key]
        if context.nil?
          context = Context.new
          contexts[key] = context
        end
        total_weight = context.total + SYMBOL_COUNT
        cumulative = 0
        candidate = 0
        while candidate < symbol
          cumulative += context.counts[candidate] + 1
          candidate += 1
        end
        weight = context.counts[symbol] + 1
        encoder.encode(cumulative, cumulative + weight, total_weight)
        context.increment(symbol)
        history = ((history << Constants::BITS_IN_A_BYTE) | symbol) & history_mask
        history_length += 1 if history_length < MAXIMUM_ORDER
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, Constants::BITS_IN_AN_INT)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "N-gram")
      decoded_order = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
      if decoded_order < 1 || decoded_order > MAXIMUM_ORDER
        raise InvalidArgumentError, "N-gram order out of range. Order: #{decoded_order}"
      end
      contexts = {}
      decoder = ArithmeticCodingEngine::Decoder.new(input)
      history_mask = (1 << (MAXIMUM_ORDER * Constants::BITS_IN_A_BYTE)) - 1
      history = 0
      history_length = 0
      length.times do
        key = context_key(history, history_length, decoded_order)
        context = contexts[key]
        if context.nil?
          context = Context.new
          contexts[key] = context
        end
        total_weight = context.total + SYMBOL_COUNT
        value = decoder.value(total_weight)
        cumulative = 0
        symbol = -1
        candidate = 0
        while candidate < SYMBOL_COUNT
          weight = context.counts[candidate] + 1
          if value < cumulative + weight
            symbol = candidate
            decoder.update(cumulative, cumulative + weight, total_weight)
            break
          end
          cumulative += weight
          candidate += 1
        end
        raise InvalidArgumentError, "N-gram decoded symbol out of range." if symbol < 0

        context.increment(symbol)
        output.write_byte(symbol)
        history = ((history << Constants::BITS_IN_A_BYTE) | symbol) & history_mask
        history_length += 1 if history_length < MAXIMUM_ORDER
      end
      nil
    end

    private

    def context_key(history, history_length, order)
      bounded_length = [order, history_length].min
      return 0 if bounded_length.zero?

      mask = (1 << (bounded_length * Constants::BITS_IN_A_BYTE)) - 1
      (bounded_length << 56) | (history & mask)
    end
  end
end
