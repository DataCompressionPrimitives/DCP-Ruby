# frozen_string_literal: true

require "digest/sha2"
require_relative "../../errors"
require_relative "../constants"
require_relative "../../io"

module DCP
  # Stateless SHA-256 helpers for byte strings and bounded bit streams.
  class Sha256
    DIGEST_BYTES = 32
    BUFFER_BYTES = Constants::BYTES_IN_A_BUFFER

    class << self
      def digest(data, offset = 0, length = nil)
        raise InvalidArgumentError, "Data must not be null." if data.nil?

        if data.is_a?(BitInputStream)
          stream_length = length.nil? ? offset : length
          return digest_stream(data, stream_length)
        end

        unless data.is_a?(String)
          raise InvalidArgumentError, "Data must be a String."
        end

        if length.nil?
          if offset < 0 || offset > data.bytesize
            raise IndexOutOfBoundsError,
                  "Invalid SHA-256 range. Offset: #{offset} Length: #{data.bytesize} Size: #{data.bytesize}"
          end
          return digest_range(data, offset, data.bytesize - offset)
        end
        digest_range(data, offset, length)
      end

      def digest_range(data, offset, length)
        raise InvalidArgumentError, "Data must not be null." if data.nil?
        raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)
        unless offset.is_a?(Integer) && length.is_a?(Integer) &&
               offset >= 0 && length >= 0 && offset <= data.bytesize - length
          raise IndexOutOfBoundsError,
                "Invalid SHA-256 range. Offset: #{offset} Length: #{length} Size: #{data.bytesize}"
        end

        Digest::SHA256.digest(data.b.byteslice(offset, length))
      end

      # Streams exactly length bytes from input through SHA-256.
      def digest_stream(input, length)
        raise InvalidArgumentError, "Input must not be null." if input.nil?
        unless input.respond_to?(:read_bytes)
          raise InvalidArgumentError, "Input must be a bit input stream."
        end
        unless length.is_a?(Integer) && length >= 0
          raise InvalidArgumentError, "SHA-256 length must be non-negative: #{length}"
        end

        hasher = Digest::SHA256.new
        remaining = length
        while remaining.positive?
          chunk = [BUFFER_BYTES, remaining].min
          begin
            data = input.read_bytes(chunk)
          rescue InvalidStateError
            raise InvalidArgumentError, "Truncated input for SHA-256."
          end
          if data.bytesize < chunk
            raise InvalidArgumentError, "Truncated input for SHA-256."
          end

          hasher.update(data)
          remaining -= chunk
        end
        hasher.digest
      end

      def hex(digest)
        raise InvalidArgumentError, "Digest must not be null." if digest.nil?
        raise InvalidArgumentError, "Digest must be a String." unless digest.is_a?(String)

        digest.b.unpack1("H*")
      end

      # Constant-time digest comparison.
      def matches(expected, actual)
        if expected.nil? || actual.nil?
          raise InvalidArgumentError, "Digests must not be null."
        end
        unless expected.is_a?(String) && actual.is_a?(String)
          raise InvalidArgumentError, "Digests must be Strings."
        end

        left = expected.b
        right = actual.b
        return false unless left.bytesize == right.bytesize

        difference = 0
        left.each_byte.with_index do |byte, index|
          difference |= byte ^ right.getbyte(index)
        end
        difference.zero?
      end
    end
  end
end
