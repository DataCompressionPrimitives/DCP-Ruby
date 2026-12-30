# frozen_string_literal: true

module DCP
  class MorseCodec
    DOT = 1
    DASH = 2
    WORD_SPACE = 3
    END_TOKEN = 0

    LETTERS = [
      ".-", "-...", "-.-.", "-..", ".", "..-.", "--.", "....", "..", ".---", "-.-", ".-..",
      "--", "-.", "---", ".--.", "--.-", ".-.", "...", "-", "..-", "...-", ".--", "-..-",
      "-.--", "--.."
    ].freeze
    DIGITS = [
      "-----", ".----", "..---", "...--", "....-", ".....", "-....", "--...", "---..", "----."
    ].freeze
    PUNCTUATION = {
      "." => ".-.-.-",
      "," => "--..--",
      "?" => "..--..",
      "'" => ".----.",
      "!" => "-.-.--",
      "/" => "-..-.",
      "(" => "-.--.",
      ")" => "-.--.-",
      "&" => ".-...",
      ":" => "---...",
      ";" => "-.-.-.",
      "=" => "-...-",
      "+" => ".-.-.",
      "-" => "-....-",
      "_" => "..--.-",
      '"' => ".-..-.",
      "$" => "...-..-",
      "@" => ".--.-."
    }.freeze

    ENCODE_TABLE = begin
      table = {}
      LETTERS.each_with_index { |code, index| table["A".ord + index] = code }
      DIGITS.each_with_index { |code, index| table["0".ord + index] = code }
      PUNCTUATION.each { |character, code| table[character.ord] = code }
      table.freeze
    end

    DECODE_TABLE = ENCODE_TABLE.each_with_object({}) do |(character, code), table|
      table[code] = character
    end.freeze

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Morse")
      length.times do
        character = BitStreamCodecSupport.read_unsigned(input, Constants::BITS_IN_A_BYTE)
        if character == 32
          write_token(output, WORD_SPACE)
          next
        end
        morse = ENCODE_TABLE[character]
        if morse.nil?
          raise InvalidArgumentError,
                "Unsupported Morse character: '#{character.chr(Encoding::UTF_8)}'"
        end

        morse.each_char do |element|
          write_token(output, element == "." ? DOT : DASH)
        end
        write_token(output, END_TOKEN)
      end
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "Morse")
      current = +""
      produced = 0
      while produced < length
        token = BitStreamCodecSupport.read_unsigned(input, 2)
        case token
        when DOT
          current << "."
        when DASH
          current << "-"
        when END_TOKEN
          raise InvalidArgumentError, "Empty Morse character code." if current.empty?

          character = DECODE_TABLE[current]
          if character.nil?
            raise InvalidArgumentError, "Unknown Morse code: #{current}"
          end

          BitStreamCodecSupport.write_unsigned(
            output, character, Constants::BITS_IN_A_BYTE
          )
          current.clear
          produced += 1
        when WORD_SPACE
          unless current.empty?
            raise InvalidArgumentError, "Word space inside Morse character."
          end

          BitStreamCodecSupport.write_unsigned(
            output, " ".ord, Constants::BITS_IN_A_BYTE
          )
          produced += 1
        else
          raise InvalidArgumentError, "Unknown Morse token: #{token}"
        end
      end
      nil
    end

    private

    def write_token(output, token)
      BitStreamCodecSupport.write_unsigned(output, token, 2)
    end
  end
end
