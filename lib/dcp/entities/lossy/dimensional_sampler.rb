# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module DimensionalSampler
    module_function

    def sample(points, dimensions)
      raise InvalidArgumentError, "Points and dimensions must not be null." if points.nil? || dimensions.nil?

      points.map do |point|
        raise InvalidArgumentError, "Point row is null." if point.nil?

        dimensions.map do |dimension|
          if dimension < 0 || dimension >= point.length
            raise InvalidArgumentError, "Dimension out of range: #{dimension}"
          end
          point[dimension]
        end
      end
    end

    def write_to(out, points, dimensions)
      sampled = sample(points, dimensions)
      BitStreamCodecSupport.write_int(out, sampled.length)
      BitStreamCodecSupport.write_int(out, dimensions.length)
      dimensions.each { |dimension| BitStreamCodecSupport.write_int(out, dimension) }
      sampled.each do |row|
        row.each { |value| BitStreamCodecSupport.write_double(out, value) }
      end
      nil
    end

    def read_from(in_stream)
      rows = BitStreamCodecSupport.read_int(in_stream)
      columns = BitStreamCodecSupport.read_int(in_stream)
      raise InvalidArgumentError, "Invalid sampled matrix dimensions." if rows < 0 || columns < 0

      columns.times { BitStreamCodecSupport.read_int(in_stream) }
      Array.new(rows) do
        Array.new(columns) { BitStreamCodecSupport.read_double(in_stream) }
      end
    end

    def read_dimensions(in_stream)
      BitStreamCodecSupport.read_int(in_stream)
      columns = BitStreamCodecSupport.read_int(in_stream)
      raise InvalidArgumentError, "Invalid sampled matrix dimensions." if columns < 0

      Array.new(columns) { BitStreamCodecSupport.read_int(in_stream) }
    end

    def flatten(values)
      raise InvalidArgumentError, "Values must not be null." if values.nil?

      rows = values.length
      columns = rows.zero? ? 0 : values[0].length
      result = []
      values.each do |row|
        if row.nil? || row.length < columns
          raise InvalidArgumentError, "Invalid matrix row length."
        end
        result.concat(row[0, columns])
      end
      result
    end
  end
end
