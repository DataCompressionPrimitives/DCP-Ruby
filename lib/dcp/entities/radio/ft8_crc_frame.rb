# frozen_string_literal: true

require_relative "../integrity/crc"

module DCP
  # FT8/FT4 77-bit source payload + 14-bit CRC framing (CRC polynomial 0x6757).
  module Ft8CrcFrame
    PAYLOAD_BITS = 77
    CRC_BITS = 14
    MESSAGE_BITS = PAYLOAD_BITS + CRC_BITS
    CRC_ZERO_PADDING_BITS = 5
    CRC_ZERO_PADDED_BITS = PAYLOAD_BITS + CRC_ZERO_PADDING_BITS
    MOST_SIGNIFICANT_BIT = 0x80

    module_function

    def compute_crc(payload_bits)
      if payload_bits.nil? || !payload_bits.respond_to?(:length) ||
         payload_bits.length != PAYLOAD_BITS
        raise InvalidArgumentError, "FT8 payload must contain 77 bits."
      end

      padded = Array.new((CRC_ZERO_PADDED_BITS + Constants::BITS_IN_A_BYTE - 1) /
                         Constants::BITS_IN_A_BYTE, 0)
      PAYLOAD_BITS.times do |bit|
        if Bit.from_bool(payload_bits[bit]).true?
          padded[bit / Constants::BITS_IN_A_BYTE] |=
            MOST_SIGNIFICANT_BIT >> (bit % Constants::BITS_IN_A_BYTE)
        end
      end
      bytes = padded.pack("C*").b
      Crc.ft8.compute_bits(bytes, CRC_ZERO_PADDED_BITS)
    end

    def append_crc(payload_bits)
      crc = compute_crc(payload_bits)
      message = Array.new(MESSAGE_BITS)
      PAYLOAD_BITS.times { |bit| message[bit] = Bit.from_bool(payload_bits[bit]) }
      CRC_BITS.times do |bit|
        message[PAYLOAD_BITS + bit] =
          (((crc >> (CRC_BITS - 1 - bit)) & 1) != 0) ? Bit::TRUE : Bit::FALSE
      end
      message
    end

    def verify(message_bits)
      if message_bits.nil? || !message_bits.respond_to?(:length) ||
         message_bits.length != MESSAGE_BITS
        raise InvalidArgumentError, "FT8 message must contain 91 bits."
      end

      payload = message_bits[0, PAYLOAD_BITS]
      crc = compute_crc(payload)
      CRC_BITS.times do |bit|
        expected = ((crc >> (CRC_BITS - 1 - bit)) & 1) != 0
        actual = Bit.from_bool(message_bits[PAYLOAD_BITS + bit]).true?
        return false if actual != expected
      end
      true
    end
  end
end
