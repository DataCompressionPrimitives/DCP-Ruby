# frozen_string_literal: true

module DCP
  class ZstandardCodec
    MAGIC = [0x28, 0xB5, 0x2F, 0xFD].freeze
    FRAME_HEADER_FCS_FLAG = 2
    FRAME_HEADER_SINGLE_SEGMENT = 1
    FRAME_HEADER_FCS_BYTES = 4
    MAXIMUM_FRAME_CONTENT_SIZE = 0xFFFFFFFF
    FRAME_HEADER_DESCRIPTOR =
      (FRAME_HEADER_FCS_FLAG << 6) | (FRAME_HEADER_SINGLE_SEGMENT << 5)
    FRAME_CONTENT_SIZE_TWO_BYTE_OFFSET = 256
    BLOCK_HEADER_BYTES = 3
    BLOCK_LAST_FLAG_BITS = 1
    BLOCK_TYPE_BITS = 2
    BLOCK_TYPE_MASK = (1 << BLOCK_TYPE_BITS) - 1
    BLOCK_SIZE_SHIFT = BLOCK_LAST_FLAG_BITS + BLOCK_TYPE_BITS
    BLOCK_SIZE_BITS = BLOCK_HEADER_BYTES * Constants::BITS_IN_A_BYTE - BLOCK_SIZE_SHIFT
    BLOCK_SIZE_MASK = (1 << BLOCK_SIZE_BITS) - 1
    MAXIMUM_BLOCK_SIZE = 128 * 1024
    ENCODE_BLOCK_SIZE = MAXIMUM_BLOCK_SIZE / 2
    BLOCK_TYPE_RAW = 0
    BLOCK_TYPE_RLE = 1
    BUFFER_SIZE = 8192

    def encode_to(output, input, hint)
      if hint.nil? || hint.negative?
        raise InvalidArgumentError, "Zstandard length hint must be non-negative."
      end
      if hint > MAXIMUM_FRAME_CONTENT_SIZE
        raise InvalidArgumentError, "Zstandard content size out of range: #{hint}"
      end

      MAGIC.each { |byte| output.write_byte(byte) }
      output.write_byte(FRAME_HEADER_DESCRIPTOR)
      BitStreamCodecSupport.write_little_endian(output, hint, FRAME_HEADER_FCS_BYTES)
      if hint.zero?
        write_block_header(output, true, BLOCK_TYPE_RAW, 0)
        return nil
      end

      remaining = hint
      while remaining.positive?
        chunk_size = [ENCODE_BLOCK_SIZE, remaining].min
        chunk = BitStreamCodecSupport.read_bytes(input, chunk_size)
        last_block = chunk_size >= remaining
        first_byte = chunk.getbyte(0)
        uniform = chunk.bytes.all? { |byte| byte == first_byte }
        if uniform
          write_block_header(output, last_block, BLOCK_TYPE_RLE, chunk_size)
          output.write_byte(first_byte)
        else
          write_block_header(output, last_block, BLOCK_TYPE_RAW, chunk_size)
          output.write_bytes(chunk)
        end
        remaining -= chunk_size
      end
      nil
    end

    def decode_from(input, output, hint)
      descriptor = read_header(input)
      expected_length = read_frame_content_size(input, descriptor)
      decoded_bytes = decode_blocks(input, output)
      if expected_length >= 0 && decoded_bytes != expected_length
        raise InvalidArgumentError,
              "Zstandard content size mismatch. " \
              "Expected: #{expected_length} Actual: #{decoded_bytes}"
      end
      if !hint.nil? && hint != decoded_bytes
        raise InvalidArgumentError,
              "Zstandard length hint mismatch. " \
              "Expected: #{hint} Actual: #{decoded_bytes}"
      end
      nil
    end

    private

    def read_header(input)
      MAGIC.each do |expected|
        unless (input.read_byte & 0xFF) == expected
          raise InvalidArgumentError, "Invalid Zstandard magic number."
        end
      end
      descriptor = input.read_byte & 0xFF
      if (descriptor & 0x08) != 0
        raise InvalidArgumentError, "Reserved Zstandard frame header bit is set."
      end
      if ((descriptor >> 2) & 1) != 0
        raise InvalidArgumentError, "Zstandard content checksum is not supported."
      end
      single_segment = ((descriptor >> 5) & 1) != 0
      input.read_byte unless single_segment
      dictionary_bytes = [0, 1, 2, 4][descriptor & 3]
      dictionary_bytes.times { input.read_byte }
      descriptor
    end

    def read_frame_content_size(input, descriptor)
      fcs_flag = (descriptor >> 6) & 3
      single_segment = ((descriptor >> 5) & 1) != 0
      fcs_bytes = if fcs_flag.zero?
                    single_segment ? 1 : 0
                  elsif fcs_flag == 1
                    2
                  elsif fcs_flag == 2
                    4
                  else
                    8
                  end
      return -1 if fcs_bytes.zero?

      expected_length = BitStreamCodecSupport.read_little_endian(input, fcs_bytes)
      if fcs_bytes == 2
        expected_length += FRAME_CONTENT_SIZE_TWO_BYTE_OFFSET
      end
      if expected_length.negative? || expected_length > MAXIMUM_FRAME_CONTENT_SIZE
        raise InvalidArgumentError,
              "Zstandard content size out of range: #{expected_length}"
      end
      expected_length
    end

    def decode_blocks(input, output)
      decoded_bytes = 0
      last_block = false
      until last_block
        block_header = (input.read_byte & 0xFF) |
                       ((input.read_byte & 0xFF) << 8) |
                       ((input.read_byte & 0xFF) << 16)
        last_block = (block_header & 1) != 0
        block_type = (block_header >> BLOCK_LAST_FLAG_BITS) & BLOCK_TYPE_MASK
        block_size = (block_header >> BLOCK_SIZE_SHIFT) & BLOCK_SIZE_MASK
        if block_size > MAXIMUM_BLOCK_SIZE
          raise InvalidArgumentError,
                "Zstandard block size exceeds maximum: #{block_size}"
        end

        decoded_bytes += decode_block(input, output, block_type, block_size)
        if decoded_bytes > MAXIMUM_FRAME_CONTENT_SIZE
          raise InvalidArgumentError, "Zstandard output too large."
        end
      end
      decoded_bytes
    end

    def decode_block(input, output, block_type, block_size)
      if block_type == BLOCK_TYPE_RAW
        decode_raw_block(input, output, block_size)
      elsif block_type == BLOCK_TYPE_RLE
        decode_rle_block(input, output, block_size)
      elsif block_type == 2
        raise InvalidArgumentError,
              "Compressed Zstandard blocks are not supported by this codec subset."
      else
        raise InvalidArgumentError, "Reserved Zstandard block type."
      end
    end

    def decode_raw_block(input, output, block_size)
      remaining = block_size
      while remaining.positive?
        chunk_size = [BUFFER_SIZE, remaining].min
        output.write_bytes(BitStreamCodecSupport.read_bytes(input, chunk_size))
        remaining -= chunk_size
      end
      block_size
    end

    def decode_rle_block(input, output, block_size)
      value = input.read_byte & 0xFF
      fill_size = [BUFFER_SIZE, block_size].min
      return 0 if fill_size.zero?

      repeated = [value].pack("C") * fill_size
      remaining = block_size
      while remaining.positive?
        chunk_size = [fill_size, remaining].min
        output.write_bytes(repeated.byteslice(0, chunk_size))
        remaining -= chunk_size
      end
      block_size
    end

    def write_block_header(output, last_block, block_type, block_size)
      header = (last_block ? 1 : 0) |
               (block_type << BLOCK_LAST_FLAG_BITS) |
               (block_size << BLOCK_SIZE_SHIFT)
      output.write_byte(header & 0xFF)
      output.write_byte((header >> 8) & 0xFF)
      output.write_byte((header >> 16) & 0xFF)
    end
  end
end
