# frozen_string_literal: true

module DCP
  class BrotliCodec
    WINDOW_BITS = 16
    WINDOW_SIZE = 1 << WINDOW_BITS
    MAXIMUM_DISTANCE = WINDOW_SIZE - 1
    MINIMUM_MATCH = 3
    MATCH_LENGTH_BITS = 8
    MAXIMUM_MATCH = MINIMUM_MATCH + (1 << MATCH_LENGTH_BITS) - 1

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Brotli")
      return if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      finder = Lz77MatchFinder.new(
        data, MAXIMUM_DISTANCE, MINIMUM_MATCH, MAXIMUM_MATCH
      )
      position = 0
      while position < data.bytesize
        match = finder.find_longest_match(position)
        if match.found?
          output.write_bit(Bit::TRUE)
          BitStreamCodecSupport.write_unsigned(output, match.distance, WINDOW_BITS)
          BitStreamCodecSupport.write_unsigned(
            output, match.length - MINIMUM_MATCH, MATCH_LENGTH_BITS
          )
          match.length.times { |offset| finder.insert(position + offset) }
          position += match.length
        else
          output.write_bit(Bit::FALSE)
          BitStreamCodecSupport.write_unsigned(
            output, data.getbyte(position), Constants::BITS_IN_A_BYTE
          )
          finder.insert(position)
          position += 1
        end
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Brotli")
      window = Array.new(WINDOW_SIZE, 0)
      output_position = 0
      while output_position < length
        if input.read_bit.true?
          distance = BitStreamCodecSupport.read_unsigned(input, WINDOW_BITS)
          match_length = BitStreamCodecSupport.read_unsigned(
            input, MATCH_LENGTH_BITS
          ) + MINIMUM_MATCH
          if distance < 1 || distance > output_position
            raise InvalidArgumentError,
                  "Invalid Brotli distance. Distance: #{distance} Position: #{output_position}"
          end
          if output_position + match_length > length
            raise InvalidArgumentError, "Brotli match exceeds declared output length."
          end

          match_length.times do
            value = window[(output_position - distance) % WINDOW_SIZE]
            window[output_position % WINDOW_SIZE] = value
            output.write_byte(value)
            output_position += 1
          end
        else
          literal = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
          window[output_position % WINDOW_SIZE] = literal
          output.write_byte(literal)
          output_position += 1
        end
      end
      nil
    end
  end
end
