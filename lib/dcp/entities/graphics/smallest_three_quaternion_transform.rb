# frozen_string_literal: true

require_relative "../transform/bit_stream_transform"
require_relative "transform_support"
require_relative "smallest_three_quaternion"

module DCP
  # Streaming transform from 32-bit float quaternions to smallest-three packed 32-bit values.
  class SmallestThreeQuaternionTransform
    include BitStreamTransform

    def forward(output, input, hint)
      count = GraphicsTransformSupport.checked_count(hint, output, input)
      count.times do
        x = GraphicsTransformSupport.read_float(input)
        y = GraphicsTransformSupport.read_float(input)
        z = GraphicsTransformSupport.read_float(input)
        w = GraphicsTransformSupport.read_float(input)
        GraphicsTransformSupport.write_int(output, SmallestThreeQuaternion.pack(x, y, z, w))
      end
      nil
    end

    def inverse(output, input, hint)
      count = GraphicsTransformSupport.checked_count(hint, output, input)
      count.times do
        packed = GraphicsTransformSupport.read_int(input)
        SmallestThreeQuaternion.unpack(packed).each do |component|
          GraphicsTransformSupport.write_float(output, component)
        end
      end
      nil
    end
  end
end
