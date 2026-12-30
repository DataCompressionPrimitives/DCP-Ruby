# frozen_string_literal: true

require_relative "../../errors"
require_relative "../constants"
require_relative "../bit"
require_relative "../../io"
require_relative "../../io/impl/byte_array_bit_input_stream"
require_relative "../../io/impl/byte_array_bit_output_stream"

module DCP
  # Independent-chunk container wrapping any byte codec with an Integer length hint.
  #
  # The container stores a fixed header, a chunkCount + 1 offset table and independently encoded
  # chunks. Callers can random-access a single chunk with decode_chunk.
  class SeekableChunkCodec
    MAGIC = "DCK1".b.freeze
    VERSION = 1
    MAGIC_BYTES = MAGIC.bytesize
    VERSION_BYTES = 1
    HEADER_BYTES = MAGIC_BYTES + VERSION_BYTES +
                   Constants::BYTES_IN_AN_INT + Constants::BYTES_IN_AN_INT +
                   Constants::BYTES_IN_A_LONG
    OFFSET_BYTES = Constants::BYTES_IN_A_LONG
    MAXIMUM_ARRAY_LENGTH = (1 << 31) - 1

    Layout = Struct.new(:chunk_size, :chunk_count, :total_length, :payload_start, :offsets,
                        keyword_init: true)

    # Immutable container hint: total logical bytes and chunk size in bytes.
    class Hint
      attr_reader :total_length, :chunk_size

      def initialize(total_length, chunk_size)
        unless total_length.is_a?(Integer) && total_length >= 0
          raise InvalidArgumentError, "Total length must be non-negative: #{total_length}"
        end
        unless chunk_size.is_a?(Integer) && chunk_size.positive?
          raise InvalidArgumentError, "Chunk size must be positive: #{chunk_size}"
        end

        @total_length = total_length
        @chunk_size = chunk_size
        freeze
      end

      def ==(other)
        other.is_a?(Hint) &&
          @total_length == other.total_length &&
          @chunk_size == other.chunk_size
      end
      alias eql? ==

      def hash
        [@total_length, @chunk_size].hash
      end

      def to_s
        "SeekableChunkCodec.Hint{totalLength=#{@total_length}, chunkSize=#{@chunk_size}}"
      end
      alias inspect to_s
    end

    attr_reader :delegate

    def initialize(delegate)
      raise InvalidArgumentError, "Delegate codec must not be null." if delegate.nil?

      @delegate = delegate
      freeze
    end

    def encode_to(output, input, hint)
      if output.nil? || input.nil?
        raise InvalidArgumentError, "Output and input streams must not be null."
      end
      raise InvalidArgumentError, "Seekable chunk hint must not be null." if hint.nil?
      unless hint.is_a?(Hint)
        raise InvalidArgumentError, "Seekable chunk hint must be a SeekableChunkCodec::Hint."
      end
      if hint.total_length > MAXIMUM_ARRAY_LENGTH
        raise InvalidArgumentError,
              "Seekable chunk encode length exceeds array limit: #{hint.total_length}"
      end

      length = hint.total_length
      begin
        data = input.read_bytes(length)
      rescue InvalidStateError
        raise InvalidArgumentError, "Truncated seekable chunk input."
      end
      container = encode(data, hint.chunk_size)
      output.write_bytes(container)
      nil
    end

    def decode_from(input, output, hint)
      if input.nil? || output.nil?
        raise InvalidArgumentError, "Input and output streams must not be null."
      end
      if !hint.nil? && !hint.is_a?(Hint)
        raise InvalidArgumentError, "Seekable chunk hint must be a SeekableChunkCodec::Hint."
      end

      begin
        magic = input.read_bytes(MAGIC_BYTES)
        validate_magic(magic)
        version = input.read_byte & 0xFF
        unless version == VERSION
          raise InvalidArgumentError, "Unsupported seekable chunk container version: #{version}"
        end

        chunk_size = read_int_from_stream(input)
        chunk_count = read_int_from_stream(input)
        total_length = read_long_from_stream(input)
      rescue InvalidStateError
        raise InvalidArgumentError, "Truncated seekable chunk container header."
      end

      validate_header(chunk_size, chunk_count, total_length)
      expected_chunk_count = chunk_count_for(total_length, chunk_size)
      if chunk_count != expected_chunk_count
        raise InvalidArgumentError, "Seekable chunk count does not match container lengths."
      end
      if !hint.nil? && (hint.total_length != total_length || hint.chunk_size != chunk_size)
        raise InvalidArgumentError, "Seekable chunk hint does not match container header."
      end

      begin
        offsets = Array.new(chunk_count + 1) { read_long_from_stream(input) }
      rescue InvalidStateError
        raise InvalidArgumentError, "Truncated seekable chunk offset table."
      end
      validate_offsets(offsets)

      decoded_total = 0
      chunk_count.times do |index|
        encoded_length_long = offsets[index + 1] - offsets[index]
        if encoded_length_long.negative? || encoded_length_long > MAXIMUM_ARRAY_LENGTH
          raise InvalidArgumentError, "Seekable chunk encoded length out of range."
        end

        encoded_length = encoded_length_long
        begin
          encoded = input.read_bytes(encoded_length)
        rescue InvalidStateError
          raise InvalidArgumentError, "Truncated seekable chunk container."
        end
        raw_length = raw_chunk_length(total_length, chunk_size, chunk_count, index)
        decoded = decode_chunk_bytes(encoded, 0, encoded_length, raw_length)
        output.write_bytes(decoded)
        decoded_total += decoded.bytesize
      end
      if decoded_total != total_length
        raise InvalidArgumentError,
              "Seekable chunk decoded length mismatch. Expected: #{total_length} " \
              "Actual: #{decoded_total}"
      end
      nil
    end

    # Encodes all chunks sequentially, or using an optional executor responding to #submit.
    def encode(data, chunk_size, executor = nil)
      raise InvalidArgumentError, "Data must not be null." if data.nil?
      raise InvalidArgumentError, "Data must be a String." unless data.is_a?(String)
      unless chunk_size.is_a?(Integer) && chunk_size.positive?
        raise InvalidArgumentError, "Chunk size must be positive: #{chunk_size}"
      end
      if data.bytesize > MAXIMUM_ARRAY_LENGTH
        raise InvalidArgumentError,
              "Seekable chunk encode length exceeds array limit: #{data.bytesize}"
      end

      chunk_count = chunk_count_for(data.bytesize, chunk_size)
      encoded_chunks = execute_chunks(executor, chunk_count) do |index|
        encode_single_chunk(data, index, chunk_size)
      end
      build_container(data.bytesize, chunk_size, chunk_count, encoded_chunks)
    end

    # Decodes all chunks sequentially, or using an optional executor responding to #submit.
    def decode(container, executor = nil)
      layout = parse(container)
      if layout.total_length > MAXIMUM_ARRAY_LENGTH
        raise InvalidArgumentError,
              "Seekable chunk decode length exceeds array limit: #{layout.total_length}"
      end

      result = String.new(encoding: Encoding::BINARY, capacity: layout.total_length)
      return result if layout.chunk_count.zero?

      chunks = execute_chunks(executor, layout.chunk_count) do |index|
        decode_chunk_from_layout(container, layout, index)
      end
      chunks.each { |chunk| result << chunk }
      result
    end

    # Decodes one independently encoded chunk at chunk_index.
    def decode_chunk(container, chunk_index)
      layout = parse(container)
      decode_chunk_from_layout(container, layout, chunk_index)
    end

    def chunk_count(container)
      parse(container).chunk_count
    end

    def chunk_size(container)
      parse(container).chunk_size
    end

    def total_length(container)
      parse(container).total_length
    end

    private

    def encode_single_chunk(data, chunk_index, chunk_size)
      raw_offset = chunk_index * chunk_size
      raw_length = [chunk_size, data.bytesize - raw_offset].min
      chunk = data.byteslice(raw_offset, raw_length)
      output = ByteArrayBitOutputStream.new
      @delegate.encode_to(output, ByteArrayBitInputStream.new(chunk), raw_length)
      output.to_bytes
    end

    def decode_chunk_from_layout(container, layout, chunk_index)
      if chunk_index < 0 || chunk_index >= layout.chunk_count
        raise IndexOutOfBoundsError,
              "Chunk index out of range. Index: #{chunk_index} Chunk count: #{layout.chunk_count}"
      end

      encoded_offset_long = layout.payload_start + layout.offsets[chunk_index]
      encoded_length_long = layout.offsets[chunk_index + 1] - layout.offsets[chunk_index]
      if encoded_offset_long.negative? || encoded_offset_long > container.bytesize ||
         encoded_length_long.negative? || encoded_length_long > MAXIMUM_ARRAY_LENGTH ||
         encoded_offset_long + encoded_length_long > container.bytesize
        raise InvalidArgumentError, "Seekable chunk offset table is invalid."
      end

      encoded_offset = encoded_offset_long
      encoded_length = encoded_length_long
      raw_length = raw_chunk_length(layout.total_length, layout.chunk_size,
                                    layout.chunk_count, chunk_index)
      decode_chunk_bytes(container, encoded_offset, encoded_length, raw_length)
    end

    def decode_chunk_bytes(encoded, encoded_offset, encoded_length, expected_raw_length)
      if encoded_offset.negative? || encoded_offset > encoded.bytesize ||
         encoded_length.negative? || encoded_offset + encoded_length > encoded.bytesize
        raise InvalidArgumentError, "Seekable chunk offset table is invalid."
      end

      output = ByteArrayBitOutputStream.new
      begin
        @delegate.decode_from(
          ByteArrayBitInputStream.new(encoded, encoded_offset, encoded_length),
          output,
          expected_raw_length
        )
      rescue InvalidStateError
        raise InvalidArgumentError, "Truncated seekable chunk payload."
      end
      decoded = output.to_bytes
      if decoded.bytesize != expected_raw_length
        raise InvalidArgumentError,
              "Seekable chunk raw length mismatch. Expected: #{expected_raw_length} " \
              "Actual: #{decoded.bytesize}"
      end
      decoded
    end

    def execute_chunks(executor, count)
      return Array.new(count) { |index| yield index } if executor.nil?

      unless executor.respond_to?(:submit)
        raise InvalidArgumentError, "Executor must respond to submit."
      end

      futures = Array.new(count) { |index| executor.submit { yield index } }
      begin
        futures.map { |future| future_result(future) }
      rescue StandardError
        futures.each { |future| future.cancel if future.respond_to?(:cancel) }
        raise
      end
    end

    def future_result(future)
      if future.respond_to?(:value)
        future.value
      elsif future.respond_to?(:get)
        future.get
      elsif future.respond_to?(:result)
        future.result
      else
        future
      end
    end

    def parse(container)
      raise InvalidArgumentError, "Container must not be null." if container.nil?
      unless container.is_a?(String)
        raise InvalidArgumentError, "Container must be a String."
      end
      if container.bytesize < HEADER_BYTES
        raise InvalidArgumentError, "Truncated seekable chunk container header."
      end

      validate_magic(container.byteslice(0, MAGIC_BYTES))
      version = container.getbyte(MAGIC_BYTES) & 0xFF
      unless version == VERSION
        raise InvalidArgumentError, "Unsupported seekable chunk container version: #{version}"
      end

      position = MAGIC_BYTES + VERSION_BYTES
      chunk_size = read_int(container, position)
      position += Constants::BYTES_IN_AN_INT
      chunk_count = read_int(container, position)
      position += Constants::BYTES_IN_AN_INT
      total_length = read_long(container, position)

      validate_header(chunk_size, chunk_count, total_length)
      expected_chunk_count = chunk_count_for(total_length, chunk_size)
      if chunk_count != expected_chunk_count
        raise InvalidArgumentError, "Seekable chunk count does not match container lengths."
      end

      table_bytes = (chunk_count + 1) * OFFSET_BYTES
      payload_start = HEADER_BYTES + table_bytes
      if payload_start > container.bytesize
        raise InvalidArgumentError, "Truncated seekable chunk offset table."
      end

      offsets = Array.new(chunk_count + 1) do |index|
        read_long(container, HEADER_BYTES + (index * OFFSET_BYTES))
      end
      validate_offsets(offsets)
      if offsets[chunk_count] > container.bytesize - payload_start
        raise InvalidArgumentError, "Truncated seekable chunk payload."
      end
      if payload_start + offsets[chunk_count] != container.bytesize
        raise InvalidArgumentError, "Seekable chunk container has trailing bytes."
      end

      Layout.new(
        chunk_size: chunk_size,
        chunk_count: chunk_count,
        total_length: total_length,
        payload_start: payload_start,
        offsets: offsets
      )
    end

    def validate_magic(magic)
      unless magic.is_a?(String) && magic.bytesize >= MAGIC_BYTES &&
             magic.byteslice(0, MAGIC_BYTES) == MAGIC
        raise InvalidArgumentError, "Invalid seekable chunk container magic."
      end
    end

    def validate_header(chunk_size, chunk_count, total_length)
      unless chunk_size.is_a?(Integer) && chunk_size.positive?
        raise InvalidArgumentError, "Chunk size must be positive: #{chunk_size}"
      end
      unless chunk_count.is_a?(Integer) && chunk_count >= 0
        raise InvalidArgumentError, "Chunk count must be non-negative: #{chunk_count}"
      end
      unless total_length.is_a?(Integer) && total_length >= 0
        raise InvalidArgumentError, "Total length must be non-negative: #{total_length}"
      end
    end

    def validate_offsets(offsets)
      if offsets.empty? || offsets[0] != 0
        raise InvalidArgumentError, "Seekable chunk offset table must start at zero."
      end

      (1...offsets.length).each do |index|
        if offsets[index] < offsets[index - 1]
          raise InvalidArgumentError, "Seekable chunk offsets must be non-decreasing."
        end
        length = offsets[index] - offsets[index - 1]
        if length > MAXIMUM_ARRAY_LENGTH
          raise InvalidArgumentError, "Seekable chunk encoded length out of range."
        end
      end
    end

    def chunk_count_for(total_length, chunk_size)
      unless chunk_size.is_a?(Integer) && chunk_size.positive?
        raise InvalidArgumentError, "Chunk size must be positive: #{chunk_size}"
      end
      return 0 if total_length.zero?

      count = (total_length / chunk_size) + (total_length % chunk_size == 0 ? 0 : 1)
      if count > MAXIMUM_ARRAY_LENGTH
        raise InvalidArgumentError, "Seekable chunk count exceeds array limit: #{count}"
      end
      count
    end

    def raw_chunk_length(total_length, chunk_size, chunk_count, index)
      return chunk_size if index < chunk_count - 1

      total_length - ((chunk_count - 1) * chunk_size)
    end

    def build_container(total_length, chunk_size, chunk_count, encoded_chunks)
      table_bytes = (chunk_count + 1) * OFFSET_BYTES
      total_bytes = HEADER_BYTES + table_bytes
      encoded_chunks.each { |chunk| total_bytes += chunk.bytesize }
      if total_bytes > MAXIMUM_ARRAY_LENGTH
        raise InvalidArgumentError,
              "Seekable chunk container exceeds array limit: #{total_bytes}"
      end

      container = String.new(encoding: Encoding::BINARY, capacity: total_bytes)
      container << MAGIC
      container << [VERSION].pack("C")
      container << [chunk_size].pack("l>")
      container << [chunk_count].pack("l>")
      container << [total_length].pack("q>")
      offset = 0
      (chunk_count + 1).times do |index|
        container << [offset].pack("q>")
        offset += encoded_chunks[index].bytesize if index < chunk_count
      end
      encoded_chunks.each { |chunk| container << chunk }
      container
    end

    def read_int(source, offset)
      source.byteslice(offset, Constants::BYTES_IN_AN_INT).unpack1("l>")
    end

    def read_long(source, offset)
      source.byteslice(offset, Constants::BYTES_IN_A_LONG).unpack1("q>")
    end

    def read_int_from_stream(input)
      value = 0
      Constants::BYTES_IN_AN_INT.times do
        value = (value << 8) | (input.read_byte & 0xFF)
      end
      value -= 1 << 32 if value >= (1 << 31)
      value
    end

    def read_long_from_stream(input)
      value = 0
      Constants::BYTES_IN_A_LONG.times do
        value = (value << 8) | (input.read_byte & 0xFF)
      end
      value -= 1 << 64 if value >= (1 << 63)
      value
    end
  end
end
