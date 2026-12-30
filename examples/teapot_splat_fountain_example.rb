# frozen_string_literal: true

require "dcp"
require_relative "teapot_obj"
require_relative "teapot_splat_lod_example"

module DCP
  module Examples
    # Progressive teapot splat LOD streaming with XOR fountain symbols.
    class TeapotSplatFountainExample
      CLUSTER_SIZE = 512
      RESIDUAL_HEADER_BYTES = 4
      SPATIAL_COMPONENTS = 3
      RESIDUAL_SYMBOL_OVERHEAD = 3
      SYMBOL_SEED = 0x7E4705BEEF

      PointSet = Struct.new(:point_count, :refined_clusters, :max_abs_error, keyword_init: true)

      Result = Struct.new(
        :splat_count, :cluster_count, :source_block_count, :symbol_count,
        :block_size_bytes, :after_parents, :after_two_residuals, :full_recovery,
        :full_round_trip,
        keyword_init: true
      )

      class << self
        def run
          splats = TeapotSplatLodExample.load_splats(TeapotObj.load.vertices)
          clusters = GaussianSplatLod.build_clusters(splats, CLUSTER_SIZE)
          cluster_count = clusters.length
          source_block_count = cluster_count * 2
          block_size = RESIDUAL_HEADER_BYTES + (CLUSTER_SIZE * SPATIAL_COMPONENTS * 8)
          source = "\0".b * (source_block_count * block_size)
          clusters.each_with_index do |cluster, index|
            parent = serialize_parent(cluster, block_size)
            residuals = serialize_residuals(cluster, block_size)
            source[index * block_size, block_size] = parent
            source[(cluster_count + index) * block_size, block_size] = residuals
          end

          source_bytes = source
          symbol_count = source_block_count * RESIDUAL_SYMBOL_OVERHEAD
          symbols = XorFountainCodec.encode(source_bytes, block_size, symbol_count, SYMBOL_SEED)
          decoder = XorFountainCodec::Decoder.new(source_block_count, block_size)

          cluster_count.times { |index| decoder.add_symbol(symbols[index]) }
          after_parents = decoder.decode_partial
          parent_points = evaluate(after_parents, clusters, cluster_count)

          (cluster_count...(cluster_count + 2)).each do |index|
            decoder.add_symbol(symbols[index])
          end
          after_two_residuals = decoder.decode_partial
          partial_points = evaluate(after_two_residuals, clusters, cluster_count)

          ((cluster_count + 2)...source_block_count).each do |index|
            decoder.add_symbol(symbols[index])
          end
          full_blocks = decoder.decode_partial
          full_points = evaluate(full_blocks, clusters, cluster_count)

          (source_block_count...symbols.length).each do |index|
            decoder.add_symbol(symbols[index])
          end
          final_blocks = decoder.decode_partial
          final_points = evaluate(final_blocks, clusters, cluster_count)

          exact = final_points.point_count == splats.length && final_points.max_abs_error.zero?
          source_block_count.times do |block|
            start = block * block_size
            final_block = final_blocks[block]
            exact &&= !final_block.nil? && final_block == source_bytes.byteslice(start, block_size)
          end

          Result.new(
            splat_count: splats.length,
            cluster_count: cluster_count,
            source_block_count: source_block_count,
            symbol_count: symbol_count,
            block_size_bytes: block_size,
            after_parents: parent_points,
            after_two_residuals: partial_points,
            full_recovery: full_points,
            full_round_trip: exact
          ).freeze
        end

        private

        def serialize_parent(cluster, block_size)
          parent = cluster.parent
          position = parent.position
          scale = parent.scale
          harmonics = parent.spherical_harmonics
          buffer = String.new(capacity: block_size, encoding: Encoding::BINARY)
          position.each { |value| buffer << [value].pack("g") }
          scale.each { |value| buffer << [value].pack("g") }
          buffer << [parent.packed_rotation].pack("l>")
          buffer << [parent.opacity].pack("g")
          buffer << [cluster.child_count].pack("l>")
          buffer << [harmonics.length].pack("l>")
          harmonics.each { |value| buffer << [value].pack("g") }
          buffer << ("\0".b * (block_size - buffer.bytesize))
          buffer
        end

        def serialize_residuals(cluster, block_size)
          parent_position = cluster.parent.position.map { |value| float32(value) }
          children = cluster.children
          buffer = String.new(capacity: block_size, encoding: Encoding::BINARY)
          buffer << [children.length].pack("l>")
          children.each do |child|
            child_position = child.position
            SPATIAL_COMPONENTS.times do |axis|
              residual = child_position[axis] - parent_position[axis]
              buffer << [residual].pack("G")
            end
          end
          buffer << ("\0".b * (block_size - buffer.bytesize))
          buffer
        end

        def evaluate(blocks, clusters, cluster_count)
          points = 0
          refined = 0
          max_abs_error = 0.0
          cluster_count.times do |cluster_index|
            parent_block = blocks[cluster_index]
            next if parent_block.nil?

            if parent_block.bytesize < 36
              raise InvalidStateError, "Truncated parent cluster block."
            end

            parent_position = Array.new(SPATIAL_COMPONENTS) do |axis|
              parent_block.byteslice(axis * 4, 4).unpack1("g")
            end
            child_count = parent_block.byteslice(32, 4).unpack1("l>")
            residual_block = blocks[cluster_count + cluster_index]
            if residual_block.nil?
              points += 1
              next
            end

            if residual_block.bytesize < 4
              raise InvalidStateError, "Residual block does not match parent cluster."
            end

            residual_count = residual_block.byteslice(0, 4).unpack1("l>")
            if residual_count != child_count ||
               residual_count != clusters[cluster_index].child_count ||
               residual_count.negative? ||
               residual_block.bytesize - 4 < residual_count * SPATIAL_COMPONENTS * 8
              raise InvalidStateError, "Residual block does not match parent cluster."
            end

            children = clusters[cluster_index].children
            offset = 4
            residual_count.times do |child_index|
              expected = children[child_index].position
              SPATIAL_COMPONENTS.times do |axis|
                residual = residual_block.byteslice(offset, 8).unpack1("G")
                offset += 8
                reconstructed = parent_position[axis] + residual
                error = (expected[axis] - reconstructed).abs
                max_abs_error = error if error > max_abs_error
              end
              points += 1
            end
            refined += 1
          end
          PointSet.new(
            point_count: points,
            refined_clusters: refined,
            max_abs_error: max_abs_error
          ).freeze
        end

        def float32(value)
          [value.to_f].pack("g").unpack1("g")
        end
      end
    end
  end
end
