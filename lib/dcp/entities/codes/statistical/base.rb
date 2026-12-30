# frozen_string_literal: true

require_relative "../../../../dcp"

module DCP
  module BufferingBitStreamCodec
    def buffering?
      true
    end
  end

  module ByteCodec
    def buffering?
      false
    end

    def encode(data, hint = nil)
      raw = normalize_bytes(data, "Data")
      resolved_hint = hint.nil? ? raw.bytesize : hint
      output = ByteArrayBitOutputStream.new
      encode_to(output, ByteArrayBitInputStream.new(raw), resolved_hint)
      output.to_bytes
    end

    def decode(data, hint = nil)
      raw = normalize_bytes(data, "Encoded data")
      output = ByteArrayBitOutputStream.new
      decode_from(ByteArrayBitInputStream.new(raw), output, hint)
      output.to_bytes
    end

    private

    def normalize_bytes(data, name)
      raise InvalidArgumentError, "#{name} must not be null." if data.nil?
      raise InvalidArgumentError, "#{name} must be a String." unless data.is_a?(String)

      data.b
    end
  end

  class StatisticalMinHeap
    def initialize(&compare)
      @items = []
      @compare = compare
    end

    def push(item)
      @items << item
      child = @items.length - 1
      while child.positive?
        parent = (child - 1) / 2
        break if @compare.call(@items[parent], @items[child]) <= 0

        @items[parent], @items[child] = @items[child], @items[parent]
        child = parent
      end
      self
    end

    def pop
      root = @items[0]
      last = @items.pop
      unless @items.empty?
        @items[0] = last
        parent = 0
        size = @items.length
        loop do
          left = (parent * 2) + 1
          break if left >= size

          right = left + 1
          best = left
          best = right if right < size && @compare.call(@items[right], @items[left]).negative?
          break if @compare.call(@items[parent], @items[best]) <= 0

          @items[parent], @items[best] = @items[best], @items[parent]
          parent = best
        end
      end
      root
    end

    def peek
      @items[0]
    end

    def empty?
      @items.empty?
    end

    def size
      @items.length
    end
    alias length size
  end

  # The entropy package is owned by another module; load it if present.
  entropy_entry = File.expand_path("../../entropy.rb", __dir__)
  require entropy_entry if File.file?(entropy_entry)
  %w[adaptive_frequency_model ans_frequency_table arithmetic_coding_engine].each do |name|
    path = File.expand_path("../../entropy/#{name}.rb", __dir__)
    require path if File.file?(path)
  end

  # Defensive fallbacks matching the shared entropy contracts, used only if the
  # entropy package has not been installed yet.
  unless defined?(DCP::AdaptiveFrequencyModel)
    class AdaptiveFrequencyModel
      SYMBOL_COUNT = 256
      RESCALE_THRESHOLD = 1 << 15

      attr_reader :total

      def initialize
        @frequencies = Array.new(SYMBOL_COUNT, 1)
        @total = SYMBOL_COUNT
      end

      def frequency(symbol)
        validate_symbol(symbol)
        @frequencies[symbol]
      end

      def cumulative(symbol)
        if symbol.negative? || symbol > SYMBOL_COUNT
          raise IndexOutOfBoundsError,
                "Symbol index out of bounds. Symbol: #{symbol}, Size: #{SYMBOL_COUNT}"
        end

        sum = 0
        symbol.times { |index| sum += @frequencies[index] }
        sum
      end

      def symbol_for_value(value)
        cumulative = 0
        @frequencies.each_with_index do |frequency, symbol|
          next_value = cumulative + frequency
          return symbol if value < next_value

          cumulative = next_value
        end
        raise InvalidArgumentError, "Adaptive model value out of range. Value: #{value}"
      end

      def update(symbol)
        validate_symbol(symbol)
        @frequencies[symbol] += 1
        @total += 1
        return unless @total >= RESCALE_THRESHOLD

        @total = 0
        SYMBOL_COUNT.times do |index|
          @frequencies[index] = (@frequencies[index] + 1) >> 1
          @total += @frequencies[index]
        end
      end

      private

      def validate_symbol(symbol)
        return if symbol >= 0 && symbol < SYMBOL_COUNT

        raise IndexOutOfBoundsError,
              "Symbol index out of bounds. Symbol: #{symbol}, Size: #{SYMBOL_COUNT}"
      end
    end
  end

  unless defined?(DCP::AnsFrequencyTable)
    module AnsFrequencyTable
      SYMBOL_COUNT = 256
      SCALE_BITS = 12
      TOTAL_FREQUENCY = 1 << SCALE_BITS

      module_function

      def normalize(counts, total_count)
        if counts.length < SYMBOL_COUNT
          raise IndexOutOfBoundsError,
                "Count table too short. Size: #{counts.length}, Required: #{SYMBOL_COUNT}"
        end
        raise InvalidArgumentError, "Total count must not be zero." if total_count.zero?

        frequencies = Array.new(SYMBOL_COUNT, 0)
        present_symbols = (0...SYMBOL_COUNT).select { |symbol| counts[symbol] > 0 }
        if present_symbols.length == 1
          frequencies[present_symbols[0]] = TOTAL_FREQUENCY
          return frequencies
        end
        raise InvalidArgumentError, "No symbols with positive count." if present_symbols.empty?

        sum = 0
        present_symbols.each do |symbol|
          quotient = (counts[symbol] * TOTAL_FREQUENCY) / total_count
          frequency = [1, quotient].max
          frequencies[symbol] = frequency
          sum += frequency
        end
        while sum < TOTAL_FREQUENCY
          best_symbol = present_symbols[0]
          present_symbols.each do |symbol|
            if counts[symbol] > counts[best_symbol] ||
               (counts[symbol] == counts[best_symbol] && symbol < best_symbol)
              best_symbol = symbol
            end
          end
          frequencies[best_symbol] += 1
          sum += 1
        end
        while sum > TOTAL_FREQUENCY
          best_symbol = -1
          present_symbols.each do |symbol|
            if frequencies[symbol] > 1 &&
               (best_symbol == -1 ||
                frequencies[symbol] > frequencies[best_symbol] ||
                (frequencies[symbol] == frequencies[best_symbol] && symbol < best_symbol))
              best_symbol = symbol
            end
          end
          raise InvalidStateError, "Unable to normalize ANS frequencies." if best_symbol == -1

          frequencies[best_symbol] -= 1
          sum -= 1
        end
        frequencies
      end

      def cumulative(frequencies)
        if frequencies.length < SYMBOL_COUNT
          raise IndexOutOfBoundsError,
                "Frequency table too short. Size: #{frequencies.length}, Required: #{SYMBOL_COUNT}"
        end

        cumulative = Array.new(SYMBOL_COUNT, 0)
        sum = 0
        SYMBOL_COUNT.times do |symbol|
          cumulative[symbol] = sum
          sum += frequencies[symbol]
        end
        cumulative
      end
    end
  end

  unless defined?(DCP::ArithmeticCodingEngine)
    class ArithmeticCodingEngine
      MASK = (1 << 32) - 1
      HALF = 1 << 31
      QUARTER = 1 << 30
      THREE_QUARTERS = QUARTER * 3

      class Encoder
        def initialize(bit_output_stream)
          @bit_output_stream = bit_output_stream
          @low = 0
          @high = MASK
          @pending_bits = 0
        end

        def encode(symbol_low, symbol_high, total)
          raise InvalidArgumentError, "Total must be positive." if total <= 0

          range = @high - @low + 1
          new_low = @low + ((range * symbol_low) / total)
          new_high = @low + ((range * symbol_high) / total) - 1
          @low = new_low
          @high = new_high
          loop do
            if @high < HALF
              output_bit(false)
              output_pending_bits(true)
            elsif @low >= HALF
              output_bit(true)
              output_pending_bits(false)
              @low -= HALF
              @high -= HALF
            elsif @low >= QUARTER && @high < THREE_QUARTERS
              @pending_bits += 1
              @low -= QUARTER
              @high -= QUARTER
            else
              break
            end
            @low = (@low << 1) & MASK
            @high = ((@high << 1) | 1) & MASK
          end
          nil
        end

        def finish
          @pending_bits += 1
          if @low < QUARTER
            output_bit(false)
            output_pending_bits(true)
          else
            output_bit(true)
            output_pending_bits(false)
          end
          nil
        end

        private

        def output_pending_bits(bit_value)
          @pending_bits.times { output_bit(bit_value) }
          @pending_bits = 0
        end

        def output_bit(bit_value)
          @bit_output_stream.write_bit(bit_value ? Bit::TRUE : Bit::FALSE)
        end
      end

      class Decoder
        def initialize(bit_input_stream)
          @bit_input_stream = bit_input_stream
          @low = 0
          @high = MASK
          code = 0
          32.times do
            code = ((code << 1) | bit_input_stream.read_bit.to_i) & MASK
          end
          @code = code
        end

        def value(total)
          raise InvalidArgumentError, "Total must be positive." if total <= 0

          range = @high - @low + 1
          ((((@code - @low) + 1) * total) - 1) / range
        end

        def update(symbol_low, symbol_high, total)
          raise InvalidArgumentError, "Total must be positive." if total <= 0

          range = @high - @low + 1
          new_low = @low + ((range * symbol_low) / total)
          new_high = @low + ((range * symbol_high) / total) - 1
          @low = new_low
          @high = new_high
          loop do
            if @high < HALF
              # No offset adjustment needed.
            elsif @low >= HALF
              @low -= HALF
              @high -= HALF
              @code -= HALF
            elsif @low >= QUARTER && @high < THREE_QUARTERS
              @low -= QUARTER
              @high -= QUARTER
              @code -= QUARTER
            else
              break
            end
            @low = (@low << 1) & MASK
            @high = ((@high << 1) | 1) & MASK
            @code = ((@code << 1) | @bit_input_stream.read_bit.to_i) & MASK
          end
          nil
        end
      end
    end
  end
end
