# frozen_string_literal: true

require "base64"
require "digest"

module DCP
  class DictionaryTransportSupport
    MASK_64 = Constants::MASK_64
    ROLLING_WINDOW_SIZE = 32
    ROLLING_BASE = 257

    class << self
      def available_dictionary_header(dictionary)
        raise InvalidArgumentError, "Dictionary must not be null." if dictionary.nil?

        encoded = Base64.strict_encode64(digest_of(dictionary))
        ":#{encoded}:"
      end

      def matches_available_dictionary(available_dictionary_header, dictionary)
        if available_dictionary_header.nil? || dictionary.nil?
          raise InvalidArgumentError, "Header and dictionary must not be null."
        end

        trimmed = trim_ascii(available_dictionary_header.b)
        if trimmed.bytesize < 2 ||
           trimmed.getbyte(0) != 0x3A ||
           trimmed.getbyte(trimmed.bytesize - 1) != 0x3A
          return false
        end
        advertised = decode_base64(trimmed.byteslice(1, trimmed.bytesize - 2))
        return false if advertised.nil?

        secure_equal?(digest_of(dictionary), advertised)
      end

      def use_as_dictionary_header(match_pattern)
        if match_pattern.nil? || match_pattern.empty?
          raise InvalidArgumentError, "Match pattern must not be null or empty."
        end
        if match_pattern.include?('"')
          raise InvalidArgumentError, "Match pattern must not contain quotes."
        end

        "match=\"#{match_pattern}\""
      end

      def use_as_dictionary_matches(use_as_dictionary_header, request_path)
        if use_as_dictionary_header.nil? || request_path.nil?
          raise InvalidArgumentError, "Header and request path must not be null."
        end

        pattern = parse_match(use_as_dictionary_header)
        return false if pattern.nil?
        if pattern.end_with?("*")
          request_path.start_with?(pattern[0...-1])
        else
          request_path == pattern
        end
      end

      def dictionary_match_ratio(dictionary, content)
        if dictionary.nil? || content.nil?
          raise InvalidArgumentError, "Dictionary and content must not be null."
        end

        dictionary_bytes = dictionary.b
        content_bytes = content.b
        if dictionary_bytes.bytesize < ROLLING_WINDOW_SIZE ||
           content_bytes.bytesize < ROLLING_WINDOW_SIZE
          return 0.0
        end

        dictionary_hashes = rolling_hashes(dictionary_bytes)
        hash_value = 0
        ROLLING_WINDOW_SIZE.times do |index|
          hash_value = append_hash(hash_value, content_bytes.getbyte(index))
        end
        matched_windows = dictionary_hashes.key?(hash_value) ? 1 : 0
        total_windows = 1
        base_power = rolling_base_power
        index = ROLLING_WINDOW_SIZE
        while index < content_bytes.bytesize
          hash_value = slide_hash(
            hash_value,
            content_bytes.getbyte(index - ROLLING_WINDOW_SIZE),
            content_bytes.getbyte(index),
            base_power
          )
          matched_windows += 1 if dictionary_hashes.key?(hash_value)
          total_windows += 1
          index += 1
        end
        matched_windows.to_f / total_windows
      end

      private

      def digest_of(dictionary)
        Digest::SHA256.digest(dictionary.b)
      end

      def secure_equal?(left, right)
        return false if left.bytesize != right.bytesize

        difference = 0
        left.bytesize.times do |index|
          difference |= left.getbyte(index) ^ right.getbyte(index)
        end
        difference.zero?
      end

      def trim_ascii(bytes)
        start = 0
        limit = bytes.bytesize
        start += 1 while start < limit && bytes.getbyte(start) <= 0x20
        limit -= 1 while limit > start && bytes.getbyte(limit - 1) <= 0x20
        bytes.byteslice(start, limit - start)
      end

      def decode_base64(encoded)
        Base64.strict_decode64(encoded)
      rescue ArgumentError
        return nil if encoded.include?("=")
        return nil unless [2, 3].include?(encoded.bytesize % 4)

        begin
          padded = encoded + ("=" * (4 - (encoded.bytesize % 4)))
          Base64.strict_decode64(padded)
        rescue ArgumentError
          nil
        end
      end

      def parse_match(header)
        marker = 'match="'
        start = header.index(marker)
        return nil if start.nil?

        value_start = start + marker.length
        ending = header.index('"', value_start)
        return nil if ending.nil?

        header[value_start...ending]
      end

      def rolling_base_power
        power = 1
        (ROLLING_WINDOW_SIZE - 1).times do
          power = (power * ROLLING_BASE) & MASK_64
        end
        power
      end

      def append_hash(hash_value, byte)
        ((hash_value * ROLLING_BASE) + (byte & 0xFF)) & MASK_64
      end

      def slide_hash(hash_value, outgoing, incoming, base_power)
        (((hash_value - ((outgoing & 0xFF) * base_power)) * ROLLING_BASE) +
          (incoming & 0xFF)) & MASK_64
      end

      def rolling_hashes(bytes)
        hashes = {}
        hash_value = 0
        ROLLING_WINDOW_SIZE.times do |index|
          hash_value = append_hash(hash_value, bytes.getbyte(index))
        end
        hashes[hash_value] = true
        base_power = rolling_base_power
        index = ROLLING_WINDOW_SIZE
        while index < bytes.bytesize
          hash_value = slide_hash(
            hash_value,
            bytes.getbyte(index - ROLLING_WINDOW_SIZE),
            bytes.getbyte(index),
            base_power
          )
          hashes[hash_value] = true
          index += 1
        end
        hashes
      end
    end
  end
end
