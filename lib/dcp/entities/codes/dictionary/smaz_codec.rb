# frozen_string_literal: true

module DCP
  class SmazCodec
    LITERAL_ESCAPE = 254
    MAXIMUM_LITERAL_RUN = 255
    ENTRIES = [
      "the ", "and ", "ing", "ion", "tion", " that", " of", " to", " in", " a",
      " is", " for", " on", " with", " as", " by", " at", "this", "be", "or",
      "an", "er", "in", "re", "on", "at", "en", "nd", "ti", "es", "te", "al",
      "ar", "st", "it", "le", "is", "ou", "it", "he", "se", "ha", "as", "to",
      "of", "th", "e ", "s ", "d ", "n ", "r ", "t ", "y ", "data", "compress",
      "primitive", "string", "code", "common", "shared", "header"
    ].freeze
    DICTIONARY = ENTRIES.map { |entry| entry.b.freeze }.freeze

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Smaz")
      data = BitStreamCodecSupport.read_bytes(input, length)
      encode_records(output, data)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Smaz")
      produced = 0
      while produced < length
        code = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        if code < DICTIONARY.length
          entry = DICTIONARY[code]
          if produced + entry.bytesize > length
            raise InvalidArgumentError, "Smaz dictionary entry exceeds hinted output."
          end

          output.write_bytes(entry)
          produced += entry.bytesize
        elsif code == LITERAL_ESCAPE
          run_length = BitStreamCodecSupport.read_unsigned(
            input, Constants::BITS_IN_A_BYTE
          )
          if produced + run_length > length
            raise InvalidArgumentError, "Smaz literal exceeds hinted output."
          end

          literal = BitStreamCodecSupport.read_bytes(input, run_length)
          output.write_bytes(literal)
          produced += run_length
        else
          raise InvalidArgumentError, "Unknown Smaz code: #{code}"
        end
      end
      nil
    end

    private

    def encode_records(output, data)
      position = 0
      while position < data.bytesize
        best_code = -1
        best_length = 0
        DICTIONARY.each_with_index do |entry, code|
          if entry.bytesize > best_length && matches?(data, position, entry)
            best_code = code
            best_length = entry.bytesize
          end
        end
        if best_code >= 0
          BitStreamCodecSupport.write_unsigned(
            output, best_code, Constants::BITS_IN_A_BYTE
          )
          position += best_length
        else
          run_start = position
          run_length = 0
          while position < data.bytesize && run_length < MAXIMUM_LITERAL_RUN
            break if DICTIONARY.any? { |entry| matches?(data, position, entry) }

            position += 1
            run_length += 1
          end
          if run_length.zero?
            run_length = 1
            position += 1
          end
          BitStreamCodecSupport.write_unsigned(
            output, LITERAL_ESCAPE, Constants::BITS_IN_A_BYTE
          )
          BitStreamCodecSupport.write_unsigned(
            output, run_length, Constants::BITS_IN_A_BYTE
          )
          output.write_bytes(data.byteslice(run_start, run_length))
        end
      end
    end

    def matches?(data, position, entry)
      return false if position + entry.bytesize > data.bytesize

      data.byteslice(position, entry.bytesize) == entry
    end
  end
end
