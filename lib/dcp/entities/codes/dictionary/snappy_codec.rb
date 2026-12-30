# frozen_string_literal: true

module DCP
  class SnappyCodec
    WINDOW_SIZE = 1 << 16
    WINDOW_MASK = WINDOW_SIZE - 1
    INT_MAX = BitStreamCodecSupport::INT_MAX

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Snappy")
      data = BitStreamCodecSupport.read_bytes(input, length)
      write_varint(output, data.bytesize)
      return if data.empty?

      finder = Lz77MatchFinder.new(data, 65_535, 4, 256)
      position = 0
      literal_start = 0
      while position < data.bytesize
        match = finder.find_longest_match(position)
        finder.insert(position)
        if match.found?
          emit_literal(output, data, literal_start, position - literal_start)
          emit_copy(output, match.distance, match.length)
          (1...match.length).each { |offset| finder.insert(position + offset) }
          position += match.length
          literal_start = position
        else
          position += 1
        end
      end
      emit_literal(output, data, literal_start, data.bytesize - literal_start)
      nil
    end

    def decode_from(input, output, _hint)
      uncompressed_length = read_varint(input)
      if uncompressed_length.negative? || uncompressed_length > INT_MAX
        raise InvalidArgumentError,
              "Snappy length out of range. Length: #{uncompressed_length}"
      end
      return if uncompressed_length.zero?

      window = Array.new(WINDOW_SIZE, 0)
      output_position = 0
      while output_position < uncompressed_length
        tag = input.read_byte & 0xFF
        tag_type = tag & 3
        if tag_type.zero?
          output_position = decode_literal(
            input, output, window, output_position,
            tag, uncompressed_length
          )
        else
          output_position = decode_copy(
            input, output, window, output_position,
            tag, tag_type, uncompressed_length
          )
        end
      end
      nil
    end

    private

    def decode_literal(input, output, window, output_position, tag, uncompressed_length)
      code = tag >> 2
      literal_length = if code < 60
                         code + 1
                       else
                         length_bytes = code - 59
                         value = 0
                         length_bytes.times do |byte_iter|
                           value |= (input.read_byte & 0xFF) << (8 * byte_iter)
                         end
                         value + 1
                       end
      if literal_length.negative? ||
         literal_length > uncompressed_length - output_position
        raise InvalidArgumentError, "Snappy literal length out of range."
      end

      literal_length.times do
        value = input.read_byte & 0xFF
        output.write_byte(value)
        window[output_position & WINDOW_MASK] = value
        output_position += 1
      end
      output_position
    end

    def decode_copy(input, output, window, output_position, tag, tag_type, uncompressed_length)
      length, offset = case tag_type
                       when 1
                         [
                           4 + ((tag >> 2) & 0x7),
                           (((tag >> 5) & 0x7) << 8) | (input.read_byte & 0xFF)
                         ]
                       when 2
                         low = input.read_byte & 0xFF
                         high = input.read_byte & 0xFF
                         [1 + (tag >> 2), low | (high << 8)]
                       else
                         [
                           1 + (tag >> 2),
                           BitStreamCodecSupport.read_little_endian(input, 4)
                         ]
                       end
      if offset < 1 || offset > output_position || offset > WINDOW_SIZE
        raise InvalidArgumentError,
              "Snappy copy offset invalid. Offset: #{offset} Position: #{output_position}"
      end
      if length > uncompressed_length - output_position
        raise InvalidArgumentError, "Snappy copy length exceeds output length."
      end

      length.times do
        value = window[(output_position - offset) & WINDOW_MASK]
        output.write_byte(value)
        window[output_position & WINDOW_MASK] = value
        output_position += 1
      end
      output_position
    end

    def emit_literal(output, data, start, length)
      return if length <= 0

      length_minus_one = length - 1
      if length_minus_one < 60
        output.write_byte(length_minus_one << 2)
      else
        length_bytes = if length_minus_one <= 0xFF
                         1
                       elsif length_minus_one <= 0xFFFF
                         2
                       elsif length_minus_one <= 0xFFFFFF
                         3
                       else
                         4
                       end
        output.write_byte((59 + length_bytes) << 2)
        length_bytes.times do |byte_iter|
          output.write_byte((length_minus_one >> (8 * byte_iter)) & 0xFF)
        end
      end
      output.write_bytes(data.byteslice(start, length))
    end

    def emit_copy(output, offset, length)
      remaining = length
      while remaining.positive?
        chunk_length = [remaining, 64].min
        output.write_byte(((chunk_length - 1) << 2) | 2)
        output.write_byte(offset & 0xFF)
        output.write_byte((offset >> 8) & 0xFF)
        remaining -= chunk_length
      end
    end

    def write_varint(output, value)
      remaining = value
      while remaining > 0x7F
        output.write_byte((remaining & 0x7F) | 0x80)
        remaining >>= 7
      end
      output.write_byte(remaining)
    end

    def read_varint(input)
      value = 0
      shift = 0
      loop do
        current_byte = input.read_byte & 0xFF
        value |= (current_byte & 0x7F) << shift
        return value if (current_byte & 0x80).zero?

        shift += 7
        raise InvalidArgumentError, "Snappy varint too long." if shift > 35
      end
    end
  end
end
