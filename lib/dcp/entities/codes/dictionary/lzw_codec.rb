# frozen_string_literal: true

module DCP
  class LzwCodec
    CODE_BITS = 12
    CLEAR_CODE = 256
    END_CODE = 257
    FIRST_CODE = 258
    MAXIMUM_CODE = 1 << CODE_BITS

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "LZW")
      return if length.zero?

      data = BitStreamCodecSupport.read_bytes(input, length)
      dictionary = initial_dictionary
      next_code = FIRST_CODE
      current_code = -1
      phrase = String.new(encoding: Encoding::BINARY)
      data.each_byte do |value|
        phrase << value
        found = dictionary[phrase]
        if found
          current_code = found
          next
        end

        write_code(output, current_code)
        if next_code < MAXIMUM_CODE
          dictionary[phrase] = next_code
          next_code += 1
        else
          write_code(output, CLEAR_CODE)
          dictionary = initial_dictionary
          next_code = FIRST_CODE
        end
        phrase = [value].pack("C")
        current_code = value
      end
      write_code(output, current_code) unless phrase.empty?
      write_code(output, END_CODE)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "LZW")
      return if length.zero?

      dictionary = [nil] * (END_CODE + 1)
      initialize_decode_dictionary(dictionary)
      next_code = FIRST_CODE
      previous_code = -1
      produced = 0
      loop do
        code = read_code(input)
        if code == CLEAR_CODE
          dictionary = [nil] * (END_CODE + 1)
          initialize_decode_dictionary(dictionary)
          next_code = FIRST_CODE
          previous_code = -1
          next
        end
        break if code == END_CODE

        raise InvalidArgumentError, "Invalid LZW code: #{code}" if code > next_code

        entry = decode_entry(dictionary, code, next_code, previous_code)
        if produced + entry.bytesize > length
          raise InvalidArgumentError, "LZW output exceeds hinted length."
        end

        output.write_bytes(entry)
        produced += entry.bytesize
        if previous_code >= 0 && next_code < MAXIMUM_CODE
          previous = dictionary[previous_code]
          if previous.nil?
            raise InvalidArgumentError, "Invalid LZW dictionary code: #{previous_code}"
          end

          added = previous + entry.byteslice(0, 1)
          if dictionary.length > next_code
            dictionary[next_code] = added
          else
            dictionary << added
          end
          next_code += 1
        end
        previous_code = code
      end
      if produced != length
        raise InvalidArgumentError,
              "LZW length mismatch. Hint: #{length} Actual: #{produced}"
      end
      nil
    end

    private

    def initial_dictionary
      dictionary = {}
      256.times { |value| dictionary[[value].pack("C")] = value }
      dictionary
    end

    def initialize_decode_dictionary(dictionary)
      256.times { |value| dictionary[value] = [value].pack("C") }
    end

    def decode_entry(dictionary, code, next_code, previous_code)
      existing = code < dictionary.length ? dictionary[code] : nil
      return existing unless existing.nil?

      if code == next_code && previous_code >= 0
        previous = dictionary[previous_code]
        if previous.nil?
          raise InvalidArgumentError, "Invalid LZW dictionary code: #{code}"
        end

        return previous + previous.byteslice(0, 1)
      end
      raise InvalidArgumentError, "Invalid LZW dictionary code: #{code}"
    end

    def write_code(output, code)
      BitStreamCodecSupport.write_unsigned(output, code, CODE_BITS)
    end

    def read_code(input)
      BitStreamCodecSupport.read_unsigned(input, CODE_BITS)
    end
  end
end
