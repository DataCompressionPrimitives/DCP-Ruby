# frozen_string_literal: true

require_relative "../transform/bit_stream_transform"
require_relative "transform_support"
require_relative "octahedral_normal"

module DCP
  # Streaming transform from 32-bit float unit normals to packed octahedral coordinates.
  class OctahedralNormalTransform
    include BitStreamTransform

    attr_reader :bits_per_component

    def initialize(bits_per_component = OctahedralNormal::DEFAULT_BITS)
      unless bits_per_component >= OctahedralNormal::MINIMUM_BITS &&
             bits_per_component <= OctahedralNormal::MAXIMUM_BITS
        raise InvalidArgumentError,
              "Octahedral bits must be in range #{OctahedralNormal::MINIMUM_BITS}-" \
              "#{OctahedralNormal::MAXIMUM_BITS}: #{bits_per_component}"
      end

      @bits_per_component = bits_per_component
    end

    def forward(output, input, hint)
      count = GraphicsTransformSupport.checked_count(hint, output, input)
      count.times do
        x = GraphicsTransformSupport.read_float(input)
        y = GraphicsTransformSupport.read_float(input)
        z = GraphicsTransformSupport.read_float(input)
        GraphicsTransformSupport.write_int(
          output,
          OctahedralNormal.pack(x, y, z, @bits_per_component)
        )
      end
      nil
    end

    def inverse(output, input, hint)
      count = GraphicsTransformSupport.checked_count(hint, output, input)
      count.times do
        packed = GraphicsTransformSupport.read_int(input)
        OctahedralNormal.unpack(packed, @bits_per_component).each do |component|
          GraphicsTransformSupport.write_float(output, component)
        end
      end
      nil
    end
  end
end
