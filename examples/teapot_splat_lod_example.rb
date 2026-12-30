# frozen_string_literal: true

require "dcp"
require_relative "teapot_obj"

module DCP
  module Examples
    # Teapot Gaussian-splat LOD clustering and wavelet attribute atlas showcase.
    class TeapotSplatLodExample
      Result = Struct.new(
        :splat_count, :cluster_count, :atlas_width, :atlas_height,
        :residuals_exact, :wavelet_error,
        keyword_init: true
      )

      class << self
        def load_splats(vertices)
          scale = [0.05, 0.05, 0.05].map { |value| float32(value) }.freeze
          opacity = float32(0.8)
          vertices.map do |vertex|
            position = [
              float32(vertex[0]),
              float32(vertex[1]),
              float32(vertex[2])
            ]
            GaussianSplatLod::Splat.new(position, scale, 0, opacity, position)
          end
        end

        def run
          vertices = TeapotObj.load.vertices
          splats = load_splats(vertices)
          clusters = GaussianSplatLod.build_clusters(splats, 32)
          exact = true
          clusters.each do |cluster|
            reconstructed = cluster.reconstruct_child_positions
            children = cluster.children
            index = 0
            while exact && index < children.length
              expected = children[index].position
              3.times do |axis|
                if (expected[axis] - reconstructed[index][axis]).abs > 1.0e-5
                  exact = false
                  break
                end
              end
              index += 1
            end
          end

          atlas = SplatAttributeAtlas.from_splats(splats)
          inverse = atlas.wavelet_forward.wavelet_inverse
          max_error = 0.0
          atlas.channels.times do |channel|
            original = atlas.plane(channel)
            restored = inverse.plane(channel)
            original.each_index do |index|
              error = (original[index] - restored[index]).abs
              max_error = error if error > max_error
            end
          end

          Result.new(
            splat_count: splats.length,
            cluster_count: clusters.length,
            atlas_width: atlas.width,
            atlas_height: atlas.height,
            residuals_exact: exact,
            wavelet_error: max_error
          ).freeze
        end

        private

        def float32(value)
          [value.to_f].pack("g").unpack1("g")
        end
      end
    end
  end
end
