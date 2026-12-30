# frozen_string_literal: true

module DCP
  # Systematic LT-style XOR fountain code with a Raptor-like systematic prefix.
  class XorFountainCodec
    DEGREE_ONE_THRESHOLD = 0.20
    DEGREE_TWO_THRESHOLD = 0.50
    DEGREE_THREE_THRESHOLD = 0.75
    MAXIMUM_RANDOM_DEGREE = 8
    DEGREE_ONE = 1
    DEGREE_TWO = 2
    DEGREE_THREE = 3
    DEGREE_FOUR = 4
    SEED_MASK = 0x7FFFFFFF
    SEED_SHIFT = 33
    SEED_MIX_MASK = 0xFFFFFFFF
    INT32_MAX = 0x7FFFFFFF

    # A single fountain symbol: its seed and XOR payload.
    class Symbol
      attr_reader :seed

      def initialize(seed, data)
        raise InvalidArgumentError, "Symbol data must not be null." if data.nil?
        raise InvalidArgumentError, "Symbol data must be a String." unless data.is_a?(String)

        @seed = seed
        @data = data.dup.force_encoding(Encoding::BINARY).freeze
      end

      def data
        @data.dup
      end

      def ==(other)
        other.is_a?(Symbol) && @seed == other.seed && @data == other.data
      end
      alias eql? ==

      def hash
        [@seed, @data].hash
      end

      def inspect
        "DCP::XorFountainCodec::Symbol(seed=#{@seed}, data=#{@data.inspect})"
      end
    end

    # Incremental Gaussian-elimination fountain decoder.
    class Decoder
      attr_reader :block_count, :block_size, :rank

      def initialize(block_count, block_size)
        raise InvalidArgumentError, "Block count must be positive." if block_count <= 0
        raise InvalidArgumentError, "Block size must be positive." if block_size <= 0

        @block_count = block_count
        @block_size = block_size
        @pivot_present = Array.new(block_count, false)
        @pivot_coefficients = Array.new(block_count) { Array.new(block_count, false) }
        @pivot_data = Array.new(block_count) { zero_bytes(block_size) }
        @rank = 0
      end

      def complete?
        @rank == @block_count
      end
      alias is_complete complete?

      def add_symbol(symbol)
        raise InvalidArgumentError, "Symbol must not be null." if symbol.nil?

        data = symbol.data.dup.force_encoding(Encoding::BINARY)
        if data.bytesize != @block_size
          raise InvalidArgumentError, "Symbol size does not match block size."
        end

        coefficients = XorFountainCodec.subset_for_symbol(@block_count, symbol.seed)
        column = next_set_bit(coefficients, 0)
        while column >= 0
          unless @pivot_present[column]
            @pivot_coefficients[column] = coefficients
            @pivot_data[column] = data
            @pivot_present[column] = true
            @rank += 1
            return true
          end
          xor_bools(coefficients, @pivot_coefficients[column])
          XorFountainCodec.xor_bytes(data, @pivot_data[column])
          column = next_set_bit(coefficients, column + 1)
        end
        unless zero_data?(data)
          raise InvalidArgumentError, "Inconsistent fountain symbols."
        end

        false
      end

      # Reconstructs source blocks recoverable from accepted symbols; unrecoverable positions are nil.
      def decode_partial
        blocks = Array.new(@block_count)
        (@block_count - 1).downto(0) do |column|
          next unless @pivot_present[column]

          data = @pivot_data[column].dup.force_encoding(Encoding::BINARY)
          solvable = true
          ((column + 1)...@block_count).each do |other|
            next unless @pivot_coefficients[column][other]

            if blocks[other].nil?
              solvable = false
              break
            end
            XorFountainCodec.xor_bytes(data, blocks[other])
          end
          blocks[column] = data if solvable
        end
        blocks
      end

      def decode(original_length = nil)
        return decode_blocks if original_length.nil?

        if original_length < 0 || original_length > @block_count * @block_size
          raise InvalidArgumentError, "Original length is out of range."
        end

        joined = decode_blocks.join
        joined.byteslice(0, original_length) || "".b
      end

      def decode_with_length(original_length)
        decode(original_length)
      end

      def decode_blocks
        unless complete?
          raise InvalidStateError, "Not enough independent fountain symbols."
        end

        blocks = decode_partial
        blocks.map do |block|
          if block.nil?
            raise InvalidStateError, "Not enough independent fountain symbols."
          end
          block
        end
      end
      private :decode_blocks

      def next_set_bit(coefficients, start)
        column = start
        while column < coefficients.length
          return column if coefficients[column]

          column += 1
        end
        -1
      end
      private :next_set_bit

      def xor_bools(target, source)
        target.each_index { |index| target[index] ^= source[index] }
      end
      private :xor_bools

      def zero_bytes(count)
        String.new(encoding: Encoding::BINARY, capacity: count).tap do |bytes|
          count.times { bytes << 0 }
        end
      end
      private :zero_bytes

      def zero_data?(data)
        data.each_byte { |value| return false unless value.zero? }
        true
      end
      private :zero_data?
    end

    # Immutable hint for StreamCodec; parameters are validated at construction.
    class Hint
      attr_reader :block_size, :original_length, :symbol_count, :seed, :block_count

      def initialize(block_size, original_length, symbol_count, seed)
        raise InvalidArgumentError, "Block size must be positive." if block_size <= 0
        raise InvalidArgumentError, "Original length must be positive." if original_length <= 0

        blocks = XorFountainCodec.compute_block_count(original_length, block_size)
        if symbol_count < blocks
          raise InvalidArgumentError, "Need at least one symbol per source block."
        end

        @block_size = block_size
        @original_length = original_length
        @symbol_count = symbol_count
        @seed = seed
        @block_count = blocks
        freeze
      end

      def ==(other)
        other.is_a?(Hint) &&
          @block_size == other.block_size &&
          @original_length == other.original_length &&
          @symbol_count == other.symbol_count &&
          @seed == other.seed
      end
      alias eql? ==

      def hash
        [@block_size, @original_length, @symbol_count, @seed].hash
      end
    end

    # Streaming adapter for fountain symbols parameterized by an immutable Hint.
    class StreamCodec
      MAGIC = "DCPFOUNT".b.freeze
      VERSION = 1

      def encode_to(output, input, hint)
        if output.nil? || input.nil? || hint.nil?
          raise InvalidArgumentError, "Output, input and hint must not be null."
        end

        data = BitStreamCodecSupport.read_bytes(input, hint.original_length)
        symbols = XorFountainCodec.encode(data, hint.block_size, hint.symbol_count, hint.seed)
        output.write_bytes(MAGIC)
        BitStreamCodecSupport.write_unsigned(output, VERSION, Constants::BITS_IN_A_BYTE)
        symbols.each do |symbol|
          BitStreamCodecSupport.write_unsigned(output, symbol.seed, Constants::BITS_IN_AN_INT)
          output.write_bytes(symbol.data)
        end
        nil
      end

      def decode_from(input, output, hint)
        if input.nil? || output.nil? || hint.nil?
          raise InvalidArgumentError, "Input, output and hint must not be null."
        end

        magic = input.read_bytes(MAGIC.bytesize)
        raise InvalidArgumentError, "Invalid fountain stream magic." unless magic == MAGIC

        version = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        unless version == VERSION
          raise InvalidArgumentError, "Unsupported fountain stream version: #{version}"
        end

        decoder = Decoder.new(hint.block_count, hint.block_size)
        hint.symbol_count.times do
          seed = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
          payload = BitStreamCodecSupport.read_bytes(input, hint.block_size)
          decoder.add_symbol(XorFountainCodec::Symbol.new(seed, payload))
        end
        decoded = decoder.decode(hint.original_length)
        output.write_bytes(decoded)
        nil
      end
    end

    class << self
      def encode(data, block_size, symbol_count, seed)
        if data.nil? || data.empty?
          raise InvalidArgumentError, "Data must not be null or empty."
        end
        raise InvalidArgumentError, "Block size must be positive." if block_size <= 0

        raw = data.b
        block_count = compute_block_count(raw.bytesize, block_size)
        if symbol_count < block_count
          raise InvalidArgumentError, "Need at least one symbol per source block."
        end

        blocks = Array.new(block_count) { zero_bytes(block_size) }
        block_count.times do |block|
          offset = block * block_size
          length = [block_size, raw.bytesize - offset].min
          length.times do |index|
            blocks[block].setbyte(index, raw.getbyte(offset + index))
          end
        end

        Array.new(symbol_count) do |index|
          symbol_seed = index < block_count ? index : random_seed(block_count, seed, index)
          coefficients = subset_for_symbol(block_count, symbol_seed)
          payload = zero_bytes(block_size)
          block_count.times do |block|
            xor_bytes(payload, blocks[block]) if coefficients[block]
          end
          XorFountainCodec::Symbol.new(symbol_seed, payload)
        end
      end

      def subset_for_symbol(block_count, symbol_seed)
        raise InvalidArgumentError, "Block count must be positive." if block_count <= 0

        if symbol_seed >= 0 && symbol_seed < block_count
          systematic = Array.new(block_count, false)
          systematic[symbol_seed] = true
          return systematic
        end

        state = Mix64Util.mix((symbol_seed & SEED_MIX_MASK) ^ Mix64Util::GAMMA)
        indices = (0...block_count).to_a
        selector = Mix64Util.unit_double(state)
        state = Mix64Util.mix(state + 1)
        degree =
          if selector < DEGREE_ONE_THRESHOLD
            DEGREE_ONE
          elsif selector < DEGREE_TWO_THRESHOLD
            DEGREE_TWO
          elsif selector < DEGREE_THREE_THRESHOLD
            DEGREE_THREE
          else
            maximum = [block_count, MAXIMUM_RANDOM_DEGREE].min
            extra =
              if maximum > DEGREE_FOUR
                Mix64Util.bounded_int(state, maximum - DEGREE_THREE)
              else
                0
              end
            DEGREE_FOUR + extra
          end
        degree = [[DEGREE_ONE, degree].max, block_count].min
        degree.times do |selected|
          remaining = block_count - selected
          swap = selected + Mix64Util.bounded_int(
            Mix64Util.mix(state + selected + 1), remaining
          )
          indices[selected], indices[swap] = indices[swap], indices[selected]
        end
        result = Array.new(block_count, false)
        degree.times { |selected| result[indices[selected]] = true }
        result
      end

      def compute_block_count(original_length, block_size)
        (original_length + block_size - 1) / block_size
      end

      def random_seed(block_count, seed, index)
        mixed = Mix64Util.mix(seed + (index * Mix64Util::GAMMA))
        candidate = (BitUtil.to_unsigned_64(mixed) >> SEED_SHIFT) & SEED_MASK
        range = INT32_MAX - block_count
        return [block_count, candidate].max if range <= 0

        block_count + (candidate % range)
      end

      def xor_bytes(target, source)
        index = 0
        size = target.bytesize
        while index < size
          target.setbyte(index, target.getbyte(index) ^ source.getbyte(index))
          index += 1
        end
        target
      end

      def zero_bytes(count)
        String.new(encoding: Encoding::BINARY, capacity: count).tap do |bytes|
          count.times { bytes << 0 }
        end
      end

      private :random_seed, :zero_bytes
    end

  end
end
