# frozen_string_literal: true

require "digest"

module DCP
  class DictionaryCodecSupport
    DIGEST_BYTES = 32

    class PrefixedBitInputStream < DCP::BitInputStream
      def initialize(prefix, remainder)
        super()
        @prefix = prefix.b
        @prefix_byte = 0
        @prefix_bit = 0
        @remainder = remainder
      end

      def read_bit
        if @prefix_byte < @prefix.bytesize
          bit = (@prefix.getbyte(@prefix_byte) >> (7 - @prefix_bit)) & 1
          @prefix_bit += 1
          if @prefix_bit == 8
            @prefix_bit = 0
            @prefix_byte += 1
          end
          return bit.zero? ? Bit::FALSE : Bit::TRUE
        end
        @remainder.read_bit
      end

      def read_byte
        if @prefix_bit.zero? && @prefix_byte < @prefix.bytesize
          value = @prefix.getbyte(@prefix_byte)
          @prefix_byte += 1
          return value
        end
        if @prefix_byte < @prefix.bytesize
          value = 0
          8.times { value = (value << 1) | read_bit.to_i }
          return value
        end
        @remainder.read_byte
      end

      def read_bytes(count)
        raise InvalidArgumentError, "Negative byte count: #{count}" if count.negative?

        remaining = count
        result = String.new(encoding: Encoding::BINARY)
        if @prefix_bit.zero? && @prefix_byte < @prefix.bytesize
          prefix_copy = [@prefix.bytesize - @prefix_byte, remaining].min
          result << @prefix.byteslice(@prefix_byte, prefix_copy)
          @prefix_byte += prefix_copy
          remaining -= prefix_copy
        end
        while remaining.positive? && @prefix_byte < @prefix.bytesize
          result << read_byte
          remaining -= 1
        end
        result << @remainder.read_bytes(remaining) if remaining.positive?
        result
      end
    end

    class << self
      def encode(output, input, hint, delegate, magic)
        if output.nil? || input.nil?
          raise InvalidArgumentError, "Output and input streams must not be null."
        end

        validate_hint(hint)
        total_length = hint.total_length
        output.write_bytes(magic.b)
        output.write_bytes(hint.digest)
        prefixed = PrefixedBitInputStream.new(hint.dictionary, input)
        delegate.encode_to(output, prefixed, total_length)
      end

      def decode(input, output, hint, delegate, magic)
        if input.nil? || output.nil?
          raise InvalidArgumentError, "Input and output streams must not be null."
        end

        validate_hint(hint)
        actual_magic = input.read_bytes(magic.bytesize)
        if actual_magic != magic.b
          raise InvalidArgumentError, "Invalid shared-dictionary stream magic."
        end

        digest = input.read_bytes(DIGEST_BYTES)
        unless secure_equal?(hint.digest, digest)
          raise InvalidArgumentError, "Shared-dictionary SHA-256 digest mismatch."
        end

        total_length = hint.total_length
        decoded_output = ByteArrayBitOutputStream.new
        delegate.decode_from(input, decoded_output, total_length)
        decoded = decoded_output.to_bytes
        dictionary = hint.dictionary
        if decoded.bytesize < dictionary.bytesize
          raise InvalidArgumentError, "Shared-dictionary decoded prefix is truncated."
        end
        if decoded.byteslice(0, dictionary.bytesize) != dictionary
          raise InvalidArgumentError, "Shared-dictionary decoded prefix does not match."
        end

        content_length = decoded.bytesize - dictionary.bytesize
        if content_length != hint.content_length
          raise InvalidArgumentError,
                "Shared-dictionary content length mismatch. " \
                "Expected: #{hint.content_length} Actual: #{content_length}"
        end

        return if content_length.zero?

        output.write_bytes(decoded.byteslice(dictionary.bytesize, content_length))
      end

      private

      def validate_hint(hint)
        raise InvalidArgumentError, "Shared-dictionary hint must not be null." if hint.nil?
      end

      def secure_equal?(left, right)
        return false if left.bytesize != right.bytesize

        difference = 0
        left.bytesize.times do |index|
          difference |= left.getbyte(index) ^ right.getbyte(index)
        end
        difference.zero?
      end
    end
  end
end
