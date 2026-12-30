# frozen_string_literal: true

require_relative "base"
require_relative "prefix_codec_support"

module DCP
  class ShannonFanoCodec
    include ByteCodec
    include BufferingBitStreamCodec

    SymbolFrequency = Struct.new(:symbol, :frequency)

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "ShannonFanoCodec")
      return nil if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      PrefixCodecSupport.encode_payload(output, data, build_tree(data))
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "ShannonFanoCodec")
      PrefixCodecSupport.decode_payload(input, output, length)
      nil
    end

    private

    def build_tree(data)
      frequencies = Array.new(Constants::SYMBOL_COUNT, 0)
      data.each_byte { |symbol| frequencies[symbol & 0xFF] += 1 }
      entries = []
      Constants::SYMBOL_COUNT.times do |symbol|
        entries << SymbolFrequency.new(symbol, frequencies[symbol]) if frequencies[symbol] > 0
      end
      entries.sort_by! { |entry| [-entry.frequency, entry.symbol] }
      build_subtree(entries, 0, entries.length)
    end

    def build_subtree(entries, start_index, end_index)
      if end_index - start_index == 1
        entry = entries[start_index]
        return PrefixCodecSupport::Node.leaf(entry.symbol, entry.frequency)
      end

      total_frequency = 0
      (start_index...end_index).each { |index| total_frequency += entries[index].frequency }
      cumulative_frequency = 0
      best_difference = (1 << 63) - 1
      best_split = start_index + 1
      ((start_index + 1)...end_index).each do |split_index|
        cumulative_frequency += entries[split_index - 1].frequency
        difference = (total_frequency - (2 * cumulative_frequency)).abs
        next unless difference < best_difference

        best_difference = difference
        best_split = split_index
      end
      left = build_subtree(entries, start_index, best_split)
      right = build_subtree(entries, best_split, end_index)
      PrefixCodecSupport::Node.internal(left, right)
    end
  end
end
