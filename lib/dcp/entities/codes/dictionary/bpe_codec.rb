# frozen_string_literal: true

module DCP
  class BpeCodec
    BASE_TOKEN_COUNT = Constants::SYMBOL_COUNT
    SMALL_TOKEN_BITS = Constants::BITS_IN_A_BYTE
    LARGE_TOKEN_BITS = Constants::BITS_IN_A_SHORT
    SMALL_TOKEN_CAPACITY = 1 << SMALL_TOKEN_BITS
    TUNED_MAXIMUM_MERGES = 256
    MAXIMUM_MERGES = TUNED_MAXIMUM_MERGES
    MAXIMUM_EXPANSION_BYTES = 4 * 1024 * 1024
    INT_MAX = BitStreamCodecSupport::INT_MAX

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "BPE")
      if length.zero?
        BitStreamCodecSupport.write_unsigned(output, 0, Constants::BITS_IN_AN_INT)
        return
      end

      data = BitStreamCodecSupport.read_bytes(input, length)
      sequence = data.bytes
      merges = []
      while merges.length < MAXIMUM_MERGES
        pair_counts = {}
        best_pair_key = -1
        best_count = 0
        (sequence.length - 1).times do |index|
          pair_key = (sequence[index] << 32) | sequence[index + 1]
          count = (pair_counts[pair_key] || 0) + 1
          pair_counts[pair_key] = count
          if count > best_count ||
             (count == best_count && (best_pair_key == -1 || pair_key < best_pair_key))
            best_count = count
            best_pair_key = pair_key
          end
        end
        break if best_count < 2

        left = best_pair_key >> 32
        right = best_pair_key & Constants::MASK_32
        new_token = BASE_TOKEN_COUNT + merges.length
        merges << [left, right]
        next_sequence = []
        index = 0
        while index < sequence.length
          if index + 1 < sequence.length &&
             sequence[index] == left && sequence[index + 1] == right
            next_sequence << new_token
            index += 2
          else
            next_sequence << sequence[index]
            index += 1
          end
        end
        sequence = next_sequence
      end

      write_header(output, sequence, merges)
      nil
    end

    def decode_from(input, output, _hint)
      token_count = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_AN_INT)
      if token_count > INT_MAX
        raise InvalidArgumentError,
              "Encoded token count out of range. Count: #{token_count}"
      end
      return if token_count.zero?

      token_bits = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
      unless [SMALL_TOKEN_BITS, LARGE_TOKEN_BITS].include?(token_bits)
        raise InvalidArgumentError, "Unsupported token width: #{token_bits}"
      end

      merge_count = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_SHORT)
      merges = Array.new(merge_count) do
        [
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_SHORT),
          BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_SHORT)
        ]
      end
      expansions = build_expansions(merges)
      emit_tokens(output, input, token_count, token_bits, expansions)
      nil
    end

    private

    def write_header(output, sequence, merges)
      BitStreamCodecSupport.write_unsigned(
        output, sequence.length, Constants::BITS_IN_AN_INT
      )
      token_bits = BASE_TOKEN_COUNT + merges.length > SMALL_TOKEN_CAPACITY ? LARGE_TOKEN_BITS : SMALL_TOKEN_BITS
      BitStreamCodecSupport.write_unsigned(
        output, token_bits, Constants::BITS_IN_A_BYTE
      )
      BitStreamCodecSupport.write_unsigned(
        output, merges.length, Constants::BITS_IN_A_SHORT
      )
      merges.each do |left, right|
        BitStreamCodecSupport.write_unsigned(output, left, Constants::BITS_IN_A_SHORT)
        BitStreamCodecSupport.write_unsigned(output, right, Constants::BITS_IN_A_SHORT)
      end
      sequence.each do |token|
        BitStreamCodecSupport.write_unsigned(output, token, token_bits)
      end
    end

    def build_expansions(merges)
      total_tokens = BASE_TOKEN_COUNT + merges.length
      expansions = Array.new(total_tokens)
      BASE_TOKEN_COUNT.times { |symbol| expansions[symbol] = [symbol].pack("C") }
      merges.each_with_index do |(left_token, right_token), merge_iter|
        new_token = BASE_TOKEN_COUNT + merge_iter
        if left_token >= new_token || right_token >= new_token
          raise InvalidArgumentError, "BPE merge references invalid token."
        end

        left = expansions[left_token]
        right = expansions[right_token]
        if left.nil? || right.nil?
          raise InvalidArgumentError, "BPE merge references invalid token."
        end

        combined = left + right
        if combined.bytesize > MAXIMUM_EXPANSION_BYTES
          raise InvalidArgumentError, "BPE expansion too large."
        end

        expansions[new_token] = combined
      end
      expansions
    end

    def emit_tokens(output, input, token_count, token_bits, expansions)
      expanded_size = 0
      token_count.times do
        token = BitStreamCodecSupport.read_unsigned(input, token_bits)
        if token >= expansions.length
          raise InvalidArgumentError, "Token out of range. Token: #{token}"
        end

        expansion = expansions[token]
        raise InvalidArgumentError, "Token has no BPE expansion." if expansion.nil?

        expanded_size += expansion.bytesize
        if expanded_size > INT_MAX - 8
          raise InvalidArgumentError, "BPE decoded output too large."
        end

        output.write_bytes(expansion)
      end
    end
  end
end
