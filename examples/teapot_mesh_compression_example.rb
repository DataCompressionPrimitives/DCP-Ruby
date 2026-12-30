# frozen_string_literal: true

require "dcp"
require_relative "teapot_obj"

module DCP
  module Examples
    # Morton-sorted frame-of-reference compression of the Utah teapot vertices.
    class TeapotMeshCompressionExample
      SCALE = 1_000_000.0

      Statistics = Struct.new(
        :vertex_count, :face_count, :raw_bytes, :compressed_bytes, :round_trip,
        keyword_init: true
      )

      class << self
        def run
          mesh = TeapotObj.load
          vertices = mesh.vertices
          count = vertices.length
          minimum = Array.new(3, Float::INFINITY)
          maximum = Array.new(3, -Float::INFINITY)
          vertices.each do |vertex|
            3.times do |axis|
              minimum[axis] = vertex[axis] if vertex[axis] < minimum[axis]
              maximum[axis] = vertex[axis] if vertex[axis] > maximum[axis]
            end
          end

          mx = []
          my = []
          mz = []
          vertices.each do |vertex|
            mx << quantize(vertex[0], minimum[0], maximum[0])
            my << quantize(vertex[1], minimum[1], maximum[1])
            mz << quantize(vertex[2], minimum[2], maximum[2])
          end
          order = Morton3D.sort_order(mx, my, mz)

          xs = []
          ys = []
          zs = []
          order.each do |vertex_index|
            vertex = vertices[vertex_index]
            xs << java_round(vertex[0] * SCALE)
            ys << java_round(vertex[1] * SCALE)
            zs << java_round(vertex[2] * SCALE)
          end

          output = ByteArrayBitOutputStream.new
          FrameOfReference.write_ints(output, xs, 256)
          FrameOfReference.write_ints(output, ys, 256)
          FrameOfReference.write_ints(output, zs, 256)
          encoded = output.to_bytes

          input_stream = ByteArrayBitInputStream.new(encoded)
          restored_x = FrameOfReference.read_ints(input_stream)
          restored_y = FrameOfReference.read_ints(input_stream)
          restored_z = FrameOfReference.read_ints(input_stream)
          round_trip = xs == restored_x && ys == restored_y && zs == restored_z

          Statistics.new(
            vertex_count: count,
            face_count: mesh.face_count,
            raw_bytes: count * 3 * 4,
            compressed_bytes: encoded.bytesize,
            round_trip: round_trip
          ).freeze
        end

        private

        def java_round(value)
          (value + 0.5).floor
        end

        def quantize(value, minimum, maximum)
          span = maximum - minimum
          return 0 if span == 0.0

          maximum_coordinate = (1 << Morton3D::BITS_PER_COORDINATE) - 1
          rounded = java_round((value - minimum) / span * maximum_coordinate)
          [[0, rounded].max, maximum_coordinate].min
        end
      end
    end
  end
end
