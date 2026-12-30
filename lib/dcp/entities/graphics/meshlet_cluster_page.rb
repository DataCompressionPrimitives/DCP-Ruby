# frozen_string_literal: true

module DCP
  # Immutable fixed-capacity meshlet page using high-water-mark local vertex indices and
  # parallelogram-predicted vertex positions.
  class MeshletClusterPage
    POSITION_COMPONENTS = 3
    MINIMUM_PREDICTOR_VERTICES = 3

    attr_reader :page_id, :max_vertices

    def initialize(page_id, max_vertices, local_indices, positions, predictors)
      @page_id = page_id
      @max_vertices = max_vertices
      @local_indices = local_indices.dup.freeze
      @local_positions = positions.dup.freeze
      @predictors = predictors.dup.freeze
    end

    def self.build(page_id, max_vertices, global_indices, global_positions)
      raise InvalidArgumentError, "Page id must be non-negative." if page_id < 0
      raise InvalidArgumentError, "Max vertices must be positive." if max_vertices <= 0
      if global_indices.nil? || global_positions.nil?
        raise InvalidArgumentError, "Indices and positions must not be null."
      end
      if (global_positions.length % POSITION_COMPONENTS) != 0
        raise InvalidArgumentError, "Global positions must contain xyz triples."
      end

      global_vertex_count = global_positions.length / POSITION_COMPONENTS
      local_by_global = {}
      local_indices = Array.new(global_indices.length, 0)
      local_positions = Array.new(max_vertices * POSITION_COMPONENTS, 0.0)
      predictors = Array.new(global_indices.length, 0)
      local_count = 0

      global_indices.each_with_index do |global_index, index|
        unless global_index.is_a?(Integer) && global_index >= 0 && global_index < global_vertex_count
          raise InvalidArgumentError, "Meshlet global vertex index out of range."
        end

        unless local_by_global.key?(global_index)
          if local_count >= max_vertices
            raise InvalidArgumentError, "Meshlet page capacity exceeded."
          end

          local = local_count
          local_count += 1
          local_by_global[global_index] = local
          POSITION_COMPONENTS.times do |axis|
            predicted = 0.0
            predictor_index = -1
            if local_count >= MINIMUM_PREDICTOR_VERTICES
              predictor_index = local - 1
              first = [0, local - 2].max * POSITION_COMPONENTS
              second = [0, local - 1].max * POSITION_COMPONENTS
              if global_vertex_count > 0
                predicted = global_positions[first + axis].to_f +
                            global_positions[second + axis].to_f -
                            global_positions[
                              ([0, local - MINIMUM_PREDICTOR_VERTICES].max * POSITION_COMPONENTS) + axis
                            ].to_f
              end
            end
            local_positions[(local * POSITION_COMPONENTS) + axis] =
              predicted + (global_positions[(global_index * POSITION_COMPONENTS) + axis].to_f - predicted)
            predictors[index] = predictor_index
          end
        end

        local = local_by_global[global_index]
        local_indices[index] = local
        predictors[index] = local
      end

      new(
        page_id,
        max_vertices,
        local_indices,
        local_positions[0, local_count * POSITION_COMPONENTS],
        predictors
      )
    end

    def local_indices
      @local_indices.dup
    end

    def local_positions
      @local_positions.dup
    end

    def predictors
      @predictors.dup
    end

    def vertex_count
      @local_positions.length / POSITION_COMPONENTS
    end

    def position(local_index)
      if local_index < 0 || local_index >= vertex_count
        raise IndexOutOfBoundsError, "Local vertex index out of range: #{local_index}"
      end

      base = local_index * POSITION_COMPONENTS
      [@local_positions[base], @local_positions[base + 1], @local_positions[base + 2]]
    end
  end
end
