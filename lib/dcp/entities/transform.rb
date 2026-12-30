# frozen_string_literal: true

require_relative "transform/bit_stream_transform"
require_relative "transform/chained_bit_stream_codec"
require_relative "transform/transform_graph_codec"

module DCP
  TransformNode = TransformGraphCodec::Node unless const_defined?(:TransformNode, false)
end
