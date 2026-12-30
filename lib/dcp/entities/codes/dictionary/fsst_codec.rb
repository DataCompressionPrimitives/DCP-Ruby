# frozen_string_literal: true

module DCP
  class FsstCodec
    MAXIMUM_SYMBOL_LENGTH = 4
    MAXIMUM_DICTIONARY_SIZE = 255
    ESCAPE_CODE = 255

    def encode_to(output, input, hint)
      input_length = BitStreamCodecSupport.checked_int_length(hint, "FSST")
      return if input_length.zero?

      data = BitStreamCodecSupport.read_bytes(input, input_length)
      dictionary = train(data)
      code_by_symbol = {}
      output.write_byte(dictionary.length)
      dictionary.each_with_index do |symbol, code|
        code_by_symbol[key_at(symbol, 0, symbol.bytesize)] = code
        output.write_byte(symbol.bytesize)
        output.write_bytes(symbol)
      end
      position = 0
      while position < data.bytesize
        best_length = 0
        best_code = -1
        maximum_length = [MAXIMUM_SYMBOL_LENGTH, data.bytesize - position].min
        maximum_length.downto(1) do |length|
          code = code_by_symbol[key_at(data, position, length)]
          unless code.nil?
            best_length = length
            best_code = code
            break
          end
        end
        if best_code >= 0
          output.write_byte(best_code)
          position += best_length
        else
          output.write_byte(ESCAPE_CODE)
          output.write_byte(data.getbyte(position))
          position += 1
        end
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "FSST")
      return if length.zero?

      dictionary_size = input.read_byte & 0xFF
      dictionary = Array.new(dictionary_size)
      dictionary_size.times do |code|
        symbol_length = input.read_byte & 0xFF
        if symbol_length < 1 || symbol_length > MAXIMUM_SYMBOL_LENGTH
          raise InvalidArgumentError, "Invalid FSST symbol length: #{symbol_length}"
        end

        dictionary[code] = BitStreamCodecSupport.read_bytes(input, symbol_length)
      end
      produced = 0
      while produced < length
        code = input.read_byte & 0xFF
        if code == ESCAPE_CODE
          output.write_byte(input.read_byte & 0xFF)
          produced += 1
        elsif code < dictionary_size
          symbol = dictionary[code]
          if produced + symbol.bytesize > length
            raise InvalidArgumentError, "FSST symbol exceeds hinted output."
          end

          output.write_bytes(symbol)
          produced += symbol.bytesize
        else
          raise InvalidArgumentError, "Invalid FSST symbol code: #{code}"
        end
      end
      nil
    end

    private

    def key_at(data, position, length)
      value = 0
      length.times { |index| value = (value << 8) | data.getbyte(position + index) }
      (length << 32) | value
    end

    def bytes_for_key(key)
      length = key >> 32
      value = key & Constants::MASK_32
      symbol = String.new(encoding: Encoding::BINARY, capacity: length)
      length.times do |index|
        symbol << ((value >> (8 * (length - 1 - index))) & 0xFF)
      end
      symbol
    end

    def train(data)
      counts = {}
      data.bytesize.times do |position|
        maximum_length = [MAXIMUM_SYMBOL_LENGTH, data.bytesize - position].min
        1.upto(maximum_length) do |length|
          key = key_at(data, position, length)
          counts[key] = (counts[key] || 0) + 1
        end
      end
      candidates = counts.keys
      candidates.sort_by! do |key|
        [-(counts[key] * (key >> 32)), -key]
      end
      limit = [MAXIMUM_DICTIONARY_SIZE, candidates.length].min
      candidates.first(limit).map { |key| bytes_for_key(key) }
    end
  end
end
