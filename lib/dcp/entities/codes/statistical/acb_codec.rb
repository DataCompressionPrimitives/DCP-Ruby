# frozen_string_literal: true

require_relative "base"

module DCP
  class AcbCodec
    include ByteCodec

    CONTEXT_ORDER = 4
    CONTEXT_MASK = 0xFFFFFFFF

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "ACB")
      contexts = {}
      history = 0
      history_length = 0
      length.times do
        symbol = input.read_byte & 0xFF
        key = context_key(history, history_length)
        predictions = contexts[key]
        position = predictions&.index(symbol)
        if position
          output.write_bit(Bit::TRUE)
          UnaryInteger.new(position).write_to(output)
          predictions.delete_at(position)
          predictions.unshift(symbol)
        else
          output.write_bit(Bit::FALSE)
          BitStreamCodecSupport.write_unsigned(output, symbol, 8)
          if predictions.nil?
            predictions = []
            contexts[key] = predictions
          end
          predictions.unshift(symbol) unless predictions.include?(symbol)
        end
        history = ((history << 8) | symbol) & CONTEXT_MASK
        history_length += 1
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "ACB")
      contexts = {}
      history = 0
      history_length = 0
      length.times do
        key = context_key(history, history_length)
        predictions = contexts[key]
        if input.read_bit.true?
          if predictions.nil? || predictions.empty?
            raise InvalidArgumentError, "ACB hit in empty prediction list."
          end

          position = UnaryInteger.read_from(input).value
          if position.negative? || position >= predictions.length
            raise InvalidArgumentError, "ACB index out of range. Index: #{position}"
          end

          symbol = predictions.delete_at(position)
          predictions.unshift(symbol)
        else
          symbol = BitStreamCodecSupport.read_unsigned(input, 8)
          if predictions.nil?
            predictions = []
            contexts[key] = predictions
          end
          predictions.unshift(symbol) unless predictions.include?(symbol)
        end
        output.write_byte(symbol)
        history = ((history << 8) | symbol) & CONTEXT_MASK
        history_length += 1
      end
      nil
    end

    private

    def context_key(history, history_length)
      bounded_length = [CONTEXT_ORDER, history_length].min
      (bounded_length << 32) | (history & CONTEXT_MASK)
    end
  end
end
