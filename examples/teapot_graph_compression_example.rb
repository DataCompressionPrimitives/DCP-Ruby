# frozen_string_literal: true

require "dcp"
require_relative "teapot_obj"

module DCP
  module Examples
    # Morton-ordered CSR graph compression on the Utah teapot mesh.
    class TeapotGraphCompressionExample
      MAGIC = "DCPGRAPH".b.freeze
      VERSION = 1
      MORTON_BITS = 10
      MORTON_MAXIMUM = (1 << MORTON_BITS) - 1
      HEADER_BYTES = MAGIC.bytesize + 1 + (4 * 4)
      MAXIMUM_INT32 = (1 << 31) - 1

      Result = Struct.new(
        :vertex_count, :triangle_count, :undirected_edge_count,
        :directed_adjacency_count, :raw_bytes, :compressed_bytes, :round_trip,
        keyword_init: true
      )

      class << self
        def run
          mesh = TeapotObj.load
          vertex_count = mesh.vertices.length
          unordered = Array.new(vertex_count) { {} }
          mesh.faces.each do |face|
            3.times do |edge|
              first = face[edge]
              second = face[(edge + 1) % 3]
              next if first == second

              unordered[first][second] = true
              unordered[second][first] = true
            end
          end

          order = morton_order(mesh.vertices)
          new_index = Array.new(vertex_count, 0)
          order.each_with_index { |vertex, index| new_index[vertex] = index }
          adjacency = order.map do |vertex|
            unordered[vertex].keys.map { |neighbor| new_index[neighbor] }.sort
          end
          directed_count = adjacency.sum(&:length)

          encoded = encode(adjacency, directed_count)
          decoded = decode(encoded)
          round_trip = decoded.length == adjacency.length &&
                       adjacency.each_with_index.all? { |row, index| row == decoded[index] }
          raw_bytes = (vertex_count * 4) + (directed_count * 4)

          Result.new(
            vertex_count: vertex_count,
            triangle_count: mesh.faces.length,
            undirected_edge_count: directed_count / 2,
            directed_adjacency_count: directed_count,
            raw_bytes: raw_bytes,
            compressed_bytes: encoded.bytesize,
            round_trip: round_trip
          ).freeze
        end

        def encode(adjacency, directed_count)
          raise InvalidArgumentError, "Adjacency must not be null." if adjacency.nil?

          rows = adjacency.map do |row|
            raise InvalidArgumentError, "Adjacency row must not be null." if row.nil?

            row
          end
          varints = ByteArrayBitOutputStream.new
          rows.each { |row| Base128Varint.write_unsigned(varints, row.length) }
          rows.each do |row|
            previous = -1
            row.each do |neighbor|
              if neighbor <= previous || neighbor >= rows.length
                raise InvalidArgumentError, "Adjacency rows must be sorted and in range."
              end

              Base128Varint.write_unsigned(varints, neighbor - previous)
              previous = neighbor
            end
          end
          varint_data = varints.to_bytes
          compressed = encode_stream(RangeCodec.new, varint_data)

          output = ByteArrayBitOutputStream.new
          output.write_bytes(MAGIC)
          UnsignedInteger.new(VERSION, 8).write_to(output)
          UnsignedInteger.new(rows.length, 32).write_to(output)
          UnsignedInteger.new(directed_count, 32).write_to(output)
          UnsignedInteger.new(varint_data.bytesize, 32).write_to(output)
          UnsignedInteger.new(compressed.bytesize, 32).write_to(output)
          output.write_bytes(compressed)
          output.to_bytes
        end

        def decode(encoded)
          raise InvalidArgumentError, "Encoded graph must not be null." if encoded.nil?
          if encoded.bytesize < HEADER_BYTES
            raise InvalidArgumentError, "Truncated graph stream header."
          end

          input_stream = ByteArrayBitInputStream.new(encoded)
          magic = input_stream.read_bytes(MAGIC.bytesize)
          raise InvalidArgumentError, "Invalid graph stream magic." unless magic == MAGIC

          version = UnsignedInteger.read_from(input_stream, 8).value
          unless version == VERSION
            raise InvalidArgumentError, "Unsupported graph stream version: #{version}"
          end
          vertex_count = read_header_int(input_stream)
          directed_count = read_header_int(input_stream)
          varint_length = read_header_int(input_stream)
          compressed_length = read_header_int(input_stream)
          if compressed_length > encoded.bytesize - HEADER_BYTES
            raise InvalidArgumentError, "Truncated graph stream."
          end

          compressed = input_stream.read_bytes(compressed_length)
          begin
            varint_data = decode_stream(RangeCodec.new, compressed, varint_length)
          rescue InvalidStateError
            raise InvalidArgumentError, "Invalid graph stream payload."
          end
          varint_input = ByteArrayBitInputStream.new(varint_data)
          degrees = Array.new(vertex_count, 0)
          total = 0
          vertex_count.times do |vertex|
            degree = read_unsigned(varint_input)
            if degree.negative? || degree > vertex_count || total + degree > directed_count
              raise InvalidArgumentError, "Invalid graph degree."
            end
            degrees[vertex] = degree
            total += degree
          end
          if total != directed_count
            raise InvalidArgumentError, "Graph degree sum does not match edge count."
          end

          degrees.map do |degree|
            row = Array.new(degree, 0)
            previous = -1
            degree.times do |index|
              delta = read_unsigned(varint_input)
              if delta < 1 || delta > vertex_count || previous + delta >= vertex_count
                raise InvalidArgumentError, "Invalid graph adjacency delta."
              end
              previous += delta
              row[index] = previous
            end
            row
          end
        end

        private

        def encode_stream(codec, input)
          output = ByteArrayBitOutputStream.new
          codec.encode_to(output, ByteArrayBitInputStream.new(input), input.bytesize)
          output.to_bytes
        end

        def decode_stream(codec, encoded, length)
          output = ByteArrayBitOutputStream.new
          codec.decode_from(ByteArrayBitInputStream.new(encoded), output, length)
          output.to_bytes
        end

        def read_header_int(input_stream)
          value = UnsignedInteger.read_from(input_stream, 32).value
          raise InvalidArgumentError, "Invalid graph stream header." if value > MAXIMUM_INT32

          value
        rescue InvalidStateError
          raise InvalidArgumentError, "Truncated graph stream header."
        end

        def read_unsigned(input_stream)
          Base128Varint.read_unsigned(input_stream)
        rescue InvalidStateError
          raise InvalidArgumentError, "Truncated graph varint stream."
        end

        def morton_order(vertices)
          minimum = Array.new(3, Float::INFINITY)
          maximum = Array.new(3, -Float::INFINITY)
          vertices.each do |vertex|
            3.times do |axis|
              minimum[axis] = vertex[axis] if vertex[axis] < minimum[axis]
              maximum[axis] = vertex[axis] if vertex[axis] > maximum[axis]
            end
          end
          x = []
          y = []
          z = []
          vertices.each do |vertex|
            x << quantize(vertex[0], minimum[0], maximum[0])
            y << quantize(vertex[1], minimum[1], maximum[1])
            z << quantize(vertex[2], minimum[2], maximum[2])
          end
          Morton3D.sort_order(x, y, z)
        end

        def quantize(value, minimum, maximum)
          return 0 if maximum <= minimum

          java_round((value - minimum) / (maximum - minimum) * MORTON_MAXIMUM)
        end

        def java_round(value)
          (value + 0.5).floor
        end
      end
    end
  end
end
