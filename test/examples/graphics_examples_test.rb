# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../examples/teapot_obj"
require_relative "../../examples/teapot_mesh_compression_example"
require_relative "../../examples/teapot_splat_lod_example"
require_relative "../../examples/teapot_splat_fountain_example"
require_relative "../../examples/teapot_graph_compression_example"
require_relative "../../examples/event_camera_morton_example"

class GraphicsExamplesTest < Minitest::Test
  include DCP
  include DCP::Examples

  def assert_invalid
    assert_raises(InvalidArgumentError) { yield }
  end

  def test_teapot_loading
    mesh = TeapotObj.load
    assert_operator mesh.vertices.length, :>, 100
    assert_operator mesh.faces.length, :>, 100
    assert_operator mesh.face_count, :>, 100
    mesh.vertices.each do |vertex|
      assert_equal 3, vertex.length
      vertex.each { |coordinate| assert_kind_of Float, coordinate }
    end
    mesh.faces.each { |face| assert_equal 3, face.length }

    parsed = TeapotObj.parse("v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nf 1 2 3 4\n")
    assert_equal 4, parsed.vertices.length
    assert_equal 1, parsed.face_count
    assert_equal [[0, 1, 2], [0, 2, 3]], parsed.faces

    assert_invalid { TeapotObj.parse(nil) }
    assert_invalid { TeapotObj.parse("v 0 0\n") }
    assert_invalid { TeapotObj.parse("v a 0 0\n") }
    assert_invalid { TeapotObj.parse("v 0 0 0\nf 1 2 3\n") }
    assert_invalid { TeapotObj.parse("v 0 0 0\nf x 1 1\n") }
  end

  def test_teapot_mesh_compression
    statistics = TeapotMeshCompressionExample.run
    assert_operator statistics.vertex_count, :>, 100
    assert_operator statistics.face_count, :>, 100
    assert statistics.round_trip
    assert_operator statistics.compressed_bytes, :<, statistics.raw_bytes
  end

  def test_teapot_splat_lod
    result = TeapotSplatLodExample.run
    assert_operator result.splat_count, :>, 100
    assert_operator result.cluster_count, :>, 0
    assert_operator result.atlas_width, :>, 0
    assert_operator result.atlas_height, :>, 0
    assert result.residuals_exact
    assert_operator result.wavelet_error, :<, 1.0e-3
  end

  def test_teapot_splat_fountain_progressive_recovery
    result = TeapotSplatFountainExample.run
    assert_equal result.cluster_count, result.after_parents.point_count
    assert_equal 0, result.after_parents.refined_clusters
    assert_operator result.after_two_residuals.point_count, :>, result.after_parents.point_count
    assert_equal 2, result.after_two_residuals.refined_clusters
    assert_equal result.splat_count, result.full_recovery.point_count
    assert_equal 0.0, result.full_recovery.max_abs_error
    assert result.full_round_trip
  end

  def test_teapot_graph_compression
    result = TeapotGraphCompressionExample.run
    assert_operator result.vertex_count, :>, 100
    assert_operator result.triangle_count, :>, 100
    assert_operator result.undirected_edge_count, :>, 100
    assert result.round_trip
    assert_operator result.compressed_bytes, :<, result.raw_bytes

    assert_invalid { TeapotGraphCompressionExample.encode(nil, 0) }
    assert_invalid { TeapotGraphCompressionExample.encode([[1], nil], 2) }
    assert_invalid { TeapotGraphCompressionExample.encode([[2, 1]], 2) }
    assert_invalid { TeapotGraphCompressionExample.encode([[1]], 1) }
    encoded = TeapotGraphCompressionExample.encode([[1], [0]], 2)
    assert_equal [[1], [0]], TeapotGraphCompressionExample.decode(encoded)
    assert_invalid { TeapotGraphCompressionExample.decode(nil) }
    assert_invalid { TeapotGraphCompressionExample.decode("".b) }
    assert_invalid { TeapotGraphCompressionExample.decode("DCPGRAPH".b) }
    assert_invalid { TeapotGraphCompressionExample.decode(("x".b * 20)) }
  end

  def test_event_camera_morton
    result = EventCameraMortonExample.run
    assert_equal 512, result.event_count
    assert_operator result.block_count, :>, 0
    assert_operator result.morton_prefix_distance, :<, result.temporal_prefix_distance
    assert_operator result.encoded_bytes, :<, result.raw_bytes
    assert result.round_trip
  end

  def test_event_camera_helpers
    events = EventCameraMortonExample.generate_events
    assert_equal 512, events.length
    assert_equal events, EventCameraMortonExample.generate_events
    ordered = EventCameraMortonExample.morton_order(events)
    assert_equal events.length, ordered.length
    assert EventCameraMortonExample.same_event_multiset(events, ordered)
    assert EventCameraMortonExample.same_event_multiset(events, events.reverse)
    refute EventCameraMortonExample.same_event_multiset(events, events[0...-1])
    assert_equal 0.0, EventCameraMortonExample.average_prefix_distance([])
  end
end
