# frozen_string_literal: true

require_relative "base"

module DCP
  class BwtResult
    attr_reader :last_column, :primary_index

    def initialize(last_column, primary_index)
      @last_column = last_column
      @primary_index = primary_index
      freeze
    end

    def ==(other)
      other.is_a?(BwtResult) &&
        @last_column == other.last_column &&
        @primary_index == other.primary_index
    end
    alias eql? ==

    def hash
      [@last_column, @primary_index].hash
    end
  end

  BurrowsWheelerResult = BwtResult

  class BurrowsWheelerCodec
    include ByteCodec
    include BufferingBitStreamCodec

    Result = BwtResult
    SYMBOL_COUNT = Constants::SYMBOL_COUNT

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "BWT")
      data = BitStreamCodecSupport.read_bytes(input, length)
      result = self.class.forward(data)
      BitStreamCodecSupport.write_unsigned(output, result.primary_index, Constants::BITS_IN_AN_INT)
      BitStreamCodecSupport.write_bytes(output, result.last_column)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "BWT")
      primary_index = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
      last_column = BitStreamCodecSupport.read_bytes(input, length)
      decoded = self.class.inverse(last_column, primary_index.to_i)
      BitStreamCodecSupport.write_bytes(output, decoded)
      nil
    end

    class << self
      def forward(data)
        raise InvalidArgumentError, "Input must not be null." if data.nil?
        raise InvalidArgumentError, "Input must be a String." unless data.is_a?(String)

        raw = data.b
        length = raw.bytesize
        return BwtResult.new("".b, 0) if length.zero?

        order = sorted_rotation_starts(raw)
        last_column = Array.new(length, 0)
        primary_index = 0
        length.times do |row|
          start = order[row]
          last_column[row] = raw.getbyte((start + length - 1) % length)
          primary_index = row if start.zero?
        end
        BwtResult.new(last_column.pack("C*"), primary_index)
      end

      def inverse(last_column, primary_index)
        raise InvalidArgumentError, "Last column must not be null." if last_column.nil?
        raise InvalidArgumentError, "Last column must be a String." unless last_column.is_a?(String)

        raw = last_column.b
        length = raw.bytesize
        return "".b if length.zero?

        unless primary_index.is_a?(Integer) && primary_index >= 0 && primary_index < length
          raise InvalidArgumentError,
                "Primary index out of range. Index: #{primary_index} Length: #{length}"
        end

        counts = Array.new(SYMBOL_COUNT, 0)
        raw.each_byte { |symbol| counts[symbol] += 1 }
        starts = Array.new(SYMBOL_COUNT, 0)
        cumulative = 0
        SYMBOL_COUNT.times do |symbol|
          starts[symbol] = cumulative
          cumulative += counts[symbol]
        end
        next_row = Array.new(length, 0)
        occurrences = Array.new(SYMBOL_COUNT, 0)
        length.times do |row|
          symbol = raw.getbyte(row)
          next_row[row] = starts[symbol] + occurrences[symbol]
          occurrences[symbol] += 1
        end
        result = Array.new(length, 0)
        row = primary_index
        (length - 1).downto(0) do |position|
          result[position] = raw.getbyte(row)
          row = next_row[row]
        end
        result.pack("C*")
      end

      private

      def sorted_rotation_starts(input)
        length = input.bytesize
        order = Array.new(length, 0)
        classes = Array.new(length, 0)
        counts = Array.new([SYMBOL_COUNT, length].max, 0)
        input.each_byte { |symbol| counts[symbol] += 1 }
        (1...SYMBOL_COUNT).each { |symbol| counts[symbol] += counts[symbol - 1] }
        (length - 1).downto(0) do |index|
          symbol = input.getbyte(index)
          counts[symbol] -= 1
          order[counts[symbol]] = index
        end
        class_count = 1
        classes[order[0]] = 0
        (1...length).each do |index|
          if input.getbyte(order[index]) != input.getbyte(order[index - 1])
            class_count += 1
          end
          classes[order[index]] = class_count - 1
        end
        shift = 1
        while shift < length && class_count < length
          new_order = Array.new(length, 0)
          length.times do |index|
            shifted = order[index] - shift
            shifted += length if shifted.negative?
            new_order[index] = shifted
          end
          class_counts = Array.new(class_count, 0)
          length.times do |index|
            class_counts[classes[new_order[index]]] += 1
          end
          (1...class_count).each do |index|
            class_counts[index] += class_counts[index - 1]
          end
          (length - 1).downto(0) do |index|
            start = new_order[index]
            clazz = classes[start]
            class_counts[clazz] -= 1
            order[class_counts[clazz]] = start
          end
          new_classes = Array.new(length, 0)
          new_class_count = 1
          new_classes[order[0]] = 0
          (1...length).each do |index|
            current = order[index]
            previous = order[index - 1]
            current_pair1 = classes[current]
            current_pair2 = classes[(current + shift) % length]
            previous_pair1 = classes[previous]
            previous_pair2 = classes[(previous + shift) % length]
            if current_pair1 != previous_pair1 || current_pair2 != previous_pair2
              new_class_count += 1
            end
            new_classes[current] = new_class_count - 1
          end
          classes = new_classes
          class_count = new_class_count
          shift <<= 1
        end
        order
      end
    end
  end
end
