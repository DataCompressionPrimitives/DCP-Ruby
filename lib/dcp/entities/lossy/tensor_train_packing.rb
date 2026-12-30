# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module TensorTrainPacking
    MAX_INT = (1 << 31) - 1

    class Core
      attr_reader :left_rank, :physical_size, :right_rank, :values

      def initialize(left_rank, physical_size, right_rank, values)
        if left_rank <= 0 || physical_size <= 0 || right_rank <= 0
          raise InvalidArgumentError, "Core dimensions must be positive."
        end
        if values.nil? || values.length != left_rank * physical_size * right_rank
          raise InvalidArgumentError, "Core value count does not match dimensions."
        end

        @left_rank = left_rank
        @physical_size = physical_size
        @right_rank = right_rank
        @values = values.map(&:to_f).freeze
        freeze
      end

      def value(left, physical, right)
        if left < 0 || left >= @left_rank ||
           physical < 0 || physical >= @physical_size ||
           right < 0 || right >= @right_rank
          raise IndexOutOfBoundsError, "Core index out of bounds."
        end

        @values[(left * @physical_size + physical) * @right_rank + right]
      end

      def raw_value(left, physical, right)
        @values[(left * @physical_size + physical) * @right_rank + right]
      end
    end

    module_function

    def pack(output, cores)
      raise InvalidArgumentError, "Output must not be null." if output.nil?
      raise InvalidArgumentError, "Cores must not be null." if cores.nil?

      BitStreamCodecSupport.write_int(output, cores.length)
      cores.each do |core|
        raise InvalidArgumentError, "Core must not be null." if core.nil?

        BitStreamCodecSupport.write_int(output, core.left_rank)
        BitStreamCodecSupport.write_int(output, core.physical_size)
        BitStreamCodecSupport.write_int(output, core.right_rank)
        core.values.each { |value| BitStreamCodecSupport.write_double(output, value) }
      end
      nil
    end

    def unpack(input)
      raise InvalidArgumentError, "Input must not be null." if input.nil?

      core_count = BitStreamCodecSupport.read_int(input)
      raise InvalidArgumentError, "Negative tensor-train core count." if core_count < 0

      Array.new(core_count) do
        left_rank = BitStreamCodecSupport.read_int(input)
        physical_size = BitStreamCodecSupport.read_int(input)
        right_rank = BitStreamCodecSupport.read_int(input)
        if left_rank <= 0 || physical_size <= 0 || right_rank <= 0
          raise InvalidArgumentError, "Invalid tensor-train core dimensions."
        end
        value_count = left_rank * physical_size * right_rank
        if value_count > MAX_INT
          raise InvalidArgumentError, "Tensor-train core is too large."
        end
        values = Array.new(value_count) { BitStreamCodecSupport.read_double(input) }
        Core.new(left_rank, physical_size, right_rank, values)
      end
    end

    def contract(cores)
      raise InvalidArgumentError, "Cores must not be null." if cores.nil?
      return [] if cores.empty?

      validate_cores(cores)
      contract_general(cores)
    end

    def contract_at(cores, coordinates, *extra)
      raise InvalidArgumentError, "Cores must not be null." if cores.nil?
      raise InvalidArgumentError, "Coordinates must not be null." if coordinates.nil?

      coordinate_list = coordinates.is_a?(Array) ? coordinates : [coordinates, *extra]
      if cores.empty? || coordinate_list.length != cores.length
        raise InvalidArgumentError, "One coordinate per core is required."
      end

      validate_cores(cores)
      state = [1.0]
      current_rank = 1
      cores.each_with_index do |core, core_index|
        physical = coordinate_list[core_index]
        if physical < 0 || physical >= core.physical_size
          raise IndexOutOfBoundsError,
                "Tensor-train coordinate out of range at core #{core_index}: #{physical}"
        end
        next_state = Array.new(core.right_rank, 0.0)
        current_rank.times do |left|
          state_value = state[left]
          next if state_value.zero?

          core.right_rank.times do |right|
            next_state[right] += state_value * core.raw_value(left, physical, right)
          end
        end
        state = next_state
        current_rank = core.right_rank
      end
      state[0]
    end

    def validate_cores(cores)
      cores.each_with_index do |core, index|
        raise InvalidArgumentError, "Core must not be null." if core.nil?

        if index.zero? && core.left_rank != 1
          raise InvalidArgumentError, "First MPS core left rank must be 1."
        end
        if index.positive? && core.left_rank != cores[index - 1].right_rank
          raise InvalidArgumentError, "Adjacent MPS core ranks do not match."
        end
      end
      if cores[-1].right_rank != 1
        raise InvalidArgumentError, "Last MPS core right rank must be 1."
      end
    end
    private_class_method :validate_cores

    def contract_general(cores)
      maximum_state_size = 1
      accumulated_dimensions = 1
      cores.each do |core|
        next_dimensions = accumulated_dimensions * core.physical_size
        next_state_size = next_dimensions * core.right_rank
        if next_dimensions > MAX_INT || next_state_size > MAX_INT
          raise InvalidArgumentError, "Tensor-train contraction state is too large."
        end
        accumulated_dimensions = next_dimensions
        maximum_state_size = [maximum_state_size, next_state_size].max
      end
      state = Array.new(maximum_state_size, 0.0)
      next_state = Array.new(maximum_state_size, 0.0)
      state[0] = 1.0
      accumulated_dimensions = 1
      current_rank = 1
      current_state_size = 1
      cores.each do |core|
        physical = core.physical_size
        next_state_size = accumulated_dimensions * physical * core.right_rank
        next_state_size.times { |index| next_state[index] = 0.0 }
        accumulated_dimensions.times do |prefix|
          physical.times do |physical_value|
            current_rank.times do |left|
              state_value = state[prefix * current_rank + left]
              next if state_value.zero?

              base = (prefix * physical + physical_value) * core.right_rank
              core.right_rank.times do |right|
                next_state[base + right] +=
                  state_value * core.raw_value(left, physical_value, right)
              end
            end
          end
        end
        accumulated_dimensions *= physical
        current_rank = core.right_rank
        current_state_size = next_state_size
        state, next_state = next_state, state
      end
      state[0, current_state_size]
    end
    private_class_method :contract_general
  end
end
