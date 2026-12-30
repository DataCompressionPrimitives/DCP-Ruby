# frozen_string_literal: true

require "digest"

module DCP
  class SharedDictionaryHint
    LONG_MAX = (1 << 63) - 1

    attr_reader :dictionary, :digest, :content_length

    def initialize(dictionary, content_length)
      raise InvalidArgumentError, "Dictionary must not be null." if dictionary.nil?
      raise InvalidArgumentError, "Dictionary must be a String." unless dictionary.is_a?(String)
      unless content_length.is_a?(Integer)
        raise InvalidArgumentError, "Content length must be an integer."
      end
      if content_length.negative?
        raise InvalidArgumentError, "Content length must be non-negative: #{content_length}"
      end
      if content_length > LONG_MAX
        raise InvalidArgumentError,
              "Content length exceeds signed 64-bit range: #{content_length}"
      end

      @dictionary = dictionary.dup.force_encoding(Encoding::BINARY).freeze
      @digest = Digest::SHA256.digest(@dictionary).freeze
      @content_length = content_length
      freeze
    end

    def total_length
      total = @dictionary.bytesize + @content_length
      raise InvalidArgumentError, "Shared-dictionary total length out of range." if total > LONG_MAX

      total
    end

    def ==(other)
      other.is_a?(SharedDictionaryHint) &&
        @content_length == other.content_length &&
        @dictionary == other.dictionary &&
        @digest == other.digest
    end
    alias eql? ==

    def hash
      [@content_length, @dictionary, @digest].hash
    end

    def inspect
      "#<DCP::SharedDictionaryHint content_length=#{@content_length} " \
        "dictionary_bytes=#{@dictionary.bytesize}>"
    end
  end
end
