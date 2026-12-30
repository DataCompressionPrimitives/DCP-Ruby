# frozen_string_literal: true

require "dcp"
require_relative "support"

module DCP
  module Examples
    # Loader for the public-domain Utah teapot OBJ fixture.
    class TeapotObj
      TEAPOT_PATH = "public/model/teapot.obj"

      Mesh = Struct.new(:vertices, :faces, :face_count, keyword_init: true)

      class << self
        def load
          parse(Support.read_fixture(TEAPOT_PATH))
        end

        def parse(text)
          raise InvalidArgumentError, "Teapot OBJ text must not be null." if text.nil?

          vertices = []
          faces = []
          face_count = 0
          text.each_line do |raw_line|
            line = raw_line.chomp
            if line.start_with?("v ")
              parts = line.split
              raise InvalidArgumentError, "Invalid teapot vertex line." if parts.length < 4

              vertices << [
                parse_coordinate(parts[1]),
                parse_coordinate(parts[2]),
                parse_coordinate(parts[3])
              ]
            elsif line.start_with?("f ")
              face_count += 1
              tokens = line.split
              polygon = tokens.drop(1).map do |token|
                face_vertex(token, vertices.length)
              end
              (1...(polygon.length - 1)).each do |index|
                faces << [polygon[0], polygon[index], polygon[index + 1]]
              end
            end
          end

          Mesh.new(
            vertices: vertices.map(&:freeze).freeze,
            faces: faces.map(&:freeze).freeze,
            face_count: face_count
          ).freeze
        end

        private

        def parse_coordinate(token)
          Float(token)
        rescue ArgumentError, TypeError
          raise InvalidArgumentError, "Invalid teapot coordinate: #{token}"
        end

        def face_vertex(token, vertex_count)
          vertex_token = token.split("/").first.to_s
          begin
            parsed = Integer(vertex_token, 10)
          rescue ArgumentError
            raise InvalidArgumentError, "Invalid teapot face vertex: #{vertex_token}"
          end
          vertex = parsed.negative? ? vertex_count + parsed : parsed - 1
          if vertex.negative? || vertex >= vertex_count
            raise InvalidArgumentError, "Invalid teapot face vertex: #{vertex_token}"
          end

          vertex
        end
      end
    end
  end
end
