# frozen_string_literal: true

require_relative "base"

module DCP
  class CabacCodec
    include ByteCodec

    CONTEXT_COUNT = 16
    RESCALE_THRESHOLD = 1 << 15

    class BinaryModel
      attr_reader :zero_counts, :one_counts

      def initialize
        @zero_counts = Array.new(CONTEXT_COUNT, 1)
        @one_counts = Array.new(CONTEXT_COUNT, 1)
      end

      def zero_count(context)
        @zero_counts[context]
      end

      def total_count(context)
        @zero_counts[context] + @one_counts[context]
      end

      def update(context, bit)
        if bit.zero?
          @zero_counts[context] += 1
        else
          @one_counts[context] += 1
        end
        return unless @zero_counts[context] + @one_counts[context] >= RESCALE_THRESHOLD

        @zero_counts[context] = (@zero_counts[context] + 1) >> 1
        @one_counts[context] = (@one_counts[context] + 1) >> 1
      end
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "CABAC")
      return nil if length.zero?

      model = BinaryModel.new
      encoder = ArithmeticCodingEngine::Encoder.new(output)
      length.times do
        input_byte = input.read_byte & 0xFF
        previous_bit = 0
        7.downto(0) do |bit_index|
          bit = (input_byte >> bit_index) & 1
          context = (bit_index << 1) | previous_bit
          zero_count = model.zero_count(context)
          total = model.total_count(context)
          if bit.zero?
            encoder.encode(0, zero_count, total)
          else
            encoder.encode(zero_count, total, total)
          end
          model.update(context, bit)
          previous_bit = bit
        end
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, 32)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "CABAC")
      return nil if length.zero?

      model = BinaryModel.new
      decoder = ArithmeticCodingEngine::Decoder.new(input)
      length.times do
        previous_bit = 0
        value = 0
        7.downto(0) do |bit_index|
          context = (bit_index << 1) | previous_bit
          zero_count = model.zero_count(context)
          total = model.total_count(context)
          symbol_value = decoder.value(total)
          if symbol_value < zero_count
            bit = 0
            decoder.update(0, zero_count, total)
          else
            bit = 1
            decoder.update(zero_count, total, total)
          end
          model.update(context, bit)
          previous_bit = bit
          value = (value << 1) | bit
        end
        output.write_byte(value)
      end
      nil
    end
  end
end
