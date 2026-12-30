# frozen_string_literal: true

require "dcp"

module DCP
  module Examples
    module TensorTrainCoordinateExample
      GRID_SIZE = 16
      RANK = 3
      GROUP_SIZE = 16
      QUERY_X = [0, 3, 8, 12, 15, 5].freeze
      QUERY_Y = [0, 7, 8, 4, 15, 11].freeze

      TensorTrainResult = Struct.new(
        :grid_size, :parameter_count, :packed_bytes, :query_count,
        :max_abs_error, :core_versus_dense_error, :pack_round_trip,
        keyword_init: true
      )
      Result = TensorTrainResult

      module_function

      def run
        first = TensorTrainPacking::Core.new(1, GRID_SIZE, RANK, first_core_values)
        second = TensorTrainPacking::Core.new(RANK, GRID_SIZE, 1, second_core_values)
        quantized = [quantize_core(first), quantize_core(second)]
        output = ByteArrayBitOutputStream.new
        TensorTrainPacking.pack(output, quantized)
        packed = output.to_bytes
        unpacked = TensorTrainPacking.unpack(ByteArrayBitInputStream.new(packed))
        pack_round_trip = unpacked.length == quantized.length &&
                          quantized.zip(unpacked).all? { |expected, actual| expected.values == actual.values }
        dense = TensorTrainPacking.contract(unpacked)
        max_abs_error = 0.0
        core_versus_dense_error = 0.0
        QUERY_X.length.times do |query|
          x_index = QUERY_X[query]
          y_index = QUERY_Y[query]
          expected = coordinate_function(coordinate(x_index), coordinate(y_index))
          via_core = TensorTrainPacking.contract_at(unpacked, [x_index, y_index])
          via_dense = dense[(x_index * GRID_SIZE) + y_index]
          max_abs_error = [max_abs_error, (expected - via_core).abs].max
          core_versus_dense_error = [core_versus_dense_error, (via_core - via_dense).abs].max
        end
        parameter_count =
          (first.left_rank * first.physical_size * first.right_rank) +
          (second.left_rank * second.physical_size * second.right_rank)
        TensorTrainResult.new(
          grid_size: GRID_SIZE,
          parameter_count: parameter_count,
          packed_bytes: packed.bytesize,
          query_count: QUERY_X.length,
          max_abs_error: max_abs_error,
          core_versus_dense_error: core_versus_dense_error,
          pack_round_trip: pack_round_trip
        )
      end

      def first_core_values
        values = Array.new(GRID_SIZE * RANK, 0.0)
        GRID_SIZE.times do |x_index|
          x = coordinate(x_index)
          values[x_index * RANK] = 0.5
          values[(x_index * RANK) + 1] = x
          values[(x_index * RANK) + 2] = 0.25 * Math.sin(Math::PI * x)
        end
        values
      end
      private_class_method :first_core_values

      def second_core_values
        values = Array.new(RANK * GRID_SIZE, 0.0)
        GRID_SIZE.times do |y_index|
          y = coordinate(y_index)
          values[y_index] = 1.0
          values[GRID_SIZE + y_index] = 0.75 * y
          values[(2 * GRID_SIZE) + y_index] = Math.cos(Math::PI * y)
        end
        values
      end
      private_class_method :second_core_values

      def quantize_core(core)
        float_values = core.values.map { |value| to_float32(value) }
        quantized = GroupWiseQuantizer.quantize(
          float_values,
          GROUP_SIZE,
          GroupWiseQuantizer::Format::INT4,
          0
        )
        restored = GroupWiseQuantizer.dequantize(quantized)
        values = restored.map(&:to_f)
        TensorTrainPacking::Core.new(
          core.left_rank,
          core.physical_size,
          core.right_rank,
          values
        )
      end
      private_class_method :quantize_core

      def coordinate(index)
        -1.0 + (2.0 * index / (GRID_SIZE - 1))
      end
      private_class_method :coordinate

      def coordinate_function(x, y)
        0.5 + (0.75 * x * y) + (0.25 * Math.sin(Math::PI * x) * Math.cos(Math::PI * y))
      end
      private_class_method :coordinate_function

      def to_float32(value)
        [value.to_f].pack("e").unpack1("e")
      end
      private_class_method :to_float32
    end

    TensorTrainResult = TensorTrainCoordinateExample::TensorTrainResult
  end
end
