# frozen_string_literal: true

module DCP
  class VariableNameCodec
    RECORD_LITERAL = 0
    RECORD_NAME_DEFINITION = 1
    RECORD_NAME_REFERENCE = 2
    MAXIMUM_NAMES = 0xFFFF

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Variable-name")
      data = BitStreamCodecSupport.read_bytes(input, length)
      encode_records(output, data)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Variable-name")
      names = []
      produced = 0
      while produced < length
        record = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        case record
        when RECORD_LITERAL
          output.write_byte(
            BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
          )
          produced += 1
        when RECORD_NAME_DEFINITION
          name_length = BitStreamCodecSupport.read_unsigned(
            input, Constants::BITS_IN_A_SHORT
          )
          if produced + name_length > length
            raise InvalidArgumentError, "Name definition exceeds hinted output length."
          end

          name = BitStreamCodecSupport.read_bytes(input, name_length)
          names << name
          output.write_bytes(name)
          produced += name_length
        when RECORD_NAME_REFERENCE
          index = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_SHORT)
          if index >= names.length
            raise InvalidArgumentError, "Name reference out of range: #{index}"
          end

          name = names[index]
          if produced + name.bytesize > length
            raise InvalidArgumentError, "Name reference exceeds hinted output length."
          end

          output.write_bytes(name)
          produced += name.bytesize
        else
          raise InvalidArgumentError, "Unknown record type: #{record}"
        end
      end
      nil
    end

    private

    def encode_records(output, data)
      names = {}
      position = 0
      while position < data.bytesize
        if name_character?(data.getbyte(position))
          ending = position + 1
          while ending < data.bytesize && name_character?(data.getbyte(ending))
            ending += 1
          end
          name = data.byteslice(position, ending - position)
          existing = names[name]
          if existing
            BitStreamCodecSupport.write_unsigned(
              output, RECORD_NAME_REFERENCE, Constants::BITS_IN_A_BYTE
            )
            BitStreamCodecSupport.write_unsigned(
              output, existing, Constants::BITS_IN_A_SHORT
            )
          else
            code = names.length
            if code > MAXIMUM_NAMES
              raise InvalidArgumentError, "Too many variable names to encode."
            end
            if name.bytesize > MAXIMUM_NAMES
              raise InvalidArgumentError, "Variable name too long."
            end

            names[name] = code
            BitStreamCodecSupport.write_unsigned(
              output, RECORD_NAME_DEFINITION, Constants::BITS_IN_A_BYTE
            )
            BitStreamCodecSupport.write_unsigned(
              output, name.bytesize, Constants::BITS_IN_A_SHORT
            )
            output.write_bytes(name)
          end
          position = ending
        else
          BitStreamCodecSupport.write_unsigned(
            output, RECORD_LITERAL, Constants::BITS_IN_A_BYTE
          )
          BitStreamCodecSupport.write_unsigned(
            output, data.getbyte(position), Constants::BITS_IN_A_BYTE
          )
          position += 1
        end
      end
    end

    def name_character?(byte)
      (byte >= 97 && byte <= 122) ||
        (byte >= 65 && byte <= 90) ||
        (byte >= 48 && byte <= 57) ||
        byte == 95
    end
  end
end
