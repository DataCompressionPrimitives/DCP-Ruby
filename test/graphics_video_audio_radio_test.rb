# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/dcp/entities/graphics"
require_relative "../lib/dcp/entities/video"
require_relative "../lib/dcp/entities/audio"
require_relative "../lib/dcp/entities/radio"

class GraphicsVideoAudioRadioTest < Minitest::Test
  include DCP

  def assert_close(actual, expected, tolerance = 1.0e-6)
    assert_equal expected.length, actual.length
    actual.each_with_index do |value, index|
      assert_in_delta expected[index], value, tolerance
    end
  end

  def assert_invalid(pattern = nil)
    error = assert_raises(InvalidArgumentError) { yield }
    assert_match(pattern, error.message) if pattern
    error
  end

  def to_bools(bits)
    bits.map { |bit| bit.respond_to?(:true?) ? bit.true? : (bit ? true : false) }
  end

  def pack_bools(bits)
    packed = Array.new((bits.length + 7) / 8, 0)
    bits.each_with_index do |bit, index|
      value = bit.respond_to?(:true?) ? bit.true? : bit
      packed[index / 8] |= 0x80 >> (index % 8) if value
    end
    packed.pack("C*").b
  end

  def snr(expected, actual)
    signal = 0.0
    noise = 0.0
    expected.each_index do |index|
      e = expected[index].to_f
      a = actual[index].to_f
      signal += e * e
      difference = e - a
      noise += difference * difference
    end
    return 99.0 if noise == 0.0

    10.0 * Math.log10(signal / noise)
  end

  # ---------------------------------------------------------------- Graphics

  def test_package_nested_type_aliases
    assert_equal GaussianSplatLod::Splat, DCP::GaussianSplatLod::Splat
    assert_equal GaussianSplatLod::Cluster, DCP::GaussianSplatLod::Cluster
    assert_equal MotionMatchingIndex::Match, DCP::MotionMatchingIndex::Match
    assert_equal TextureBlockTranscoder::Format::BC7, 1
    assert_equal FactorizedRvq::Result, DCP::FactorizedRvq::Result
    assert_equal SemanticAudioRvq::Frame, DCP::SemanticAudioRvq::Frame
    assert_equal SinusoidalVocoder::Frame, DCP::SinusoidalVocoder::Frame
    assert_equal SinusoidalVocoder::Sinusoid, DCP::SinusoidalVocoder::Sinusoid
    assert_equal XorFountainCodec::Symbol, DCP::XorFountainCodec::Symbol
    assert_equal XorFountainCodec::Decoder, DCP::XorFountainCodec::Decoder
    assert_equal XorFountainCodec::Hint, DCP::XorFountainCodec::Hint
    assert_equal XorFountainCodec::StreamCodec, DCP::XorFountainCodec::StreamCodec
  end

  def test_blendshape_masks_validation_and_enforcement
    groups = [[0, 1], [2, 3, 4]]
    assert BlendshapeMask.is_valid(0, groups)
    assert BlendshapeMask.is_valid((1 << 0) | (1 << 4), groups)
    refute BlendshapeMask.is_valid((1 << 0) | (1 << 1), groups)
    assert_equal((1 << 0) | (1 << 2),
                 BlendshapeMask.enforce((1 << 0) | (1 << 1) | (1 << 2) | (1 << 4), groups))
    assert_equal((1 << 0) | (1 << 2),
                 BlendshapeMask.combine(1 << 0, (1 << 1) | (1 << 2), groups))
    assert_invalid { BlendshapeMask.is_valid(-1, groups) }
    assert_invalid { BlendshapeMask.is_valid(0, nil) }
    assert_invalid { BlendshapeMask.is_valid(0, [nil]) }
    assert_invalid { BlendshapeMask.is_valid(0, [[]]) }
    assert_invalid { BlendshapeMask.is_valid(0, [[-1]]) }
    assert_invalid { BlendshapeMask.is_valid(0, [[31]]) }
    assert_invalid { BlendshapeMask.is_valid(0, [[1, 1]]) }
    assert_invalid { BlendshapeMask.combine(-1, 0, groups) }
    assert_invalid { BlendshapeMask.combine(0, -1, groups) }
  end

  def test_morton3d_encode_decode_and_stable_sort
    assert_equal 0, Morton3D.encode(0, 0, 0)
    assert_equal 1, Morton3D.encode(1, 0, 0)
    assert_equal 2, Morton3D.encode(0, 1, 0)
    assert_equal 4, Morton3D.encode(0, 0, 1)
    assert_equal 7, Morton3D.encode(1, 1, 1)
    points = [
      [0, 0, 0],
      [1, 0, 0],
      [0, 1, 0],
      [0, 0, 1],
      [(1 << 21) - 1, (1 << 20) - 1, (1 << 19) - 1]
    ]
    points.each do |point|
      assert_equal point, Morton3D.decode(Morton3D.encode(*point))
    end
    x = [3, 0, 1, 2]
    y = [0, 1, 0, 1]
    z = [0, 1, 2, 0]
    order = Morton3D.sort_order(x, y, z)
    assert_equal 4, order.length
    previous = -1
    order.each do |index|
      code = Morton3D.encode(x[index], y[index], z[index])
      assert code >= previous
      previous = code
    end
    assert_equal [0, 1], Morton3D.sort_order([1, 1], [1, 1], [1, 1])
    assert_equal [], Morton3D.sort_order([], [], [])
    assert_invalid { Morton3D.encode(-1, 0, 0) }
    assert_invalid { Morton3D.encode(1 << 21, 0, 0) }
    assert_invalid { Morton3D.decode(-1) }
    assert_invalid { Morton3D.sort_order(nil, [], []) }
    assert_invalid { Morton3D.sort_order([0], [0, 0], [0]) }
  end

  def test_meshlet_cluster_page_local_indices_and_positions
    global_indices = [10, 11, 10, 12]
    global_positions = Array.new(39, 0.0)
    13.times do |vertex|
      global_positions[vertex * 3] = vertex.to_f
      global_positions[(vertex * 3) + 1] = vertex * 2.0
      global_positions[(vertex * 3) + 2] = vertex * -1.0
    end
    page = MeshletClusterPage.build(3, 4, global_indices, global_positions)
    assert_equal 3, page.page_id
    assert_equal 3, page.vertex_count
    assert_equal 4, page.local_indices.length
    assert_equal [0, 1, 0, 2], page.local_indices
    assert_equal [0, 1, 0, 2], page.predictors
    assert_equal [11.0, 22.0, -11.0], page.position(1)
    assert_equal [10.0, 20.0, -10.0], page.position(0)
    assert_invalid { MeshletClusterPage.build(-1, 4, global_indices, global_positions) }
    assert_invalid { MeshletClusterPage.build(0, 0, global_indices, global_positions) }
    assert_invalid { MeshletClusterPage.build(0, 4, nil, global_positions) }
    assert_invalid { MeshletClusterPage.build(0, 4, global_indices, nil) }
    assert_invalid { MeshletClusterPage.build(0, 4, global_indices, [0.0, 0.0]) }
    assert_invalid { MeshletClusterPage.build(0, 4, [-1], global_positions) }
    assert_invalid { MeshletClusterPage.build(0, 1, [0, 1], global_positions) }
    assert_raises(IndexOutOfBoundsError) { page.position(-1) }
    assert_raises(IndexOutOfBoundsError) { page.position(3) }
  end

  def test_motion_matching_index_nearest_and_validation
    index = MotionMatchingIndex.new([[0.0, 0.0], [1.0, 0.0], [4.0, 5.0], [1.0, 1.0]])
    assert_equal 4, index.size
    assert_equal 2, index.dimensions
    nearest = index.find_nearest([0.9, 0.1])
    assert_equal 1, nearest.index
    assert_in_delta Math.sqrt(0.02), nearest.distance, 1.0e-6
    tie = index.find_nearest([0.5, 0.0])
    assert_equal 0, tie.index
    assert_invalid { MotionMatchingIndex.new(nil) }
    assert_invalid { MotionMatchingIndex.new([]) }
    assert_invalid { MotionMatchingIndex.new([[]]) }
    assert_invalid { MotionMatchingIndex.new([[1.0], [1.0, 2.0]]) }
    assert_invalid { MotionMatchingIndex.new([[Float::NAN]]) }
    assert_invalid { index.find_nearest(nil) }
    assert_invalid { index.find_nearest([1.0]) }
    assert_invalid { index.find_nearest([Float::NAN, 0.0]) }
  end

  def test_octahedral_normal_accuracy_and_validation
    normals = [
      [0.0, 0.0, 1.0],
      [0.0, 0.0, -1.0],
      [1.0, 0.0, 0.0],
      [-1.0, 0.0, 0.0],
      [0.0, 1.0, 0.0],
      [0.0, -1.0, 0.0],
      [0.48, -0.64, 0.6],
      [-0.3, 0.4, -0.8660254]
    ]
    expected_packed = [524_800, 1_048_575, 525_311, 524_288, 1_048_064, 512, 329_358, 947_331]
    normals.each_with_index do |normal, index|
      packed = OctahedralNormal.pack(normal[0], normal[1], normal[2], 10)
      assert_equal expected_packed[index], packed
      unpacked = OctahedralNormal.unpack(packed, 10)
      dot = (unpacked[0] * normal[0]) + (unpacked[1] * normal[1]) + (unpacked[2] * normal[2])
      assert dot > 0.999, "Normal dot too low: #{dot}"
    end
    zero = OctahedralNormal.unpack(OctahedralNormal.pack(0.0, 0.0, 0.0, 10), 10)
    assert_in_delta 1.0, zero[2], 0.01
    source_normal = [0.3, -0.5, 0.8]
    source_length = Math.sqrt(source_normal.sum { |component| component * component })
    (OctahedralNormal::MINIMUM_BITS..OctahedralNormal::MAXIMUM_BITS).each do |bits|
      packed = OctahedralNormal.pack(source_normal[0], source_normal[1], source_normal[2], bits)
      assert packed >= 0 && packed < (1 << (2 * bits))
      unpacked = OctahedralNormal.unpack(packed, bits)
      dot = 3.times.sum { |axis| unpacked[axis] * source_normal[axis] / source_length }
      assert dot > 0.9
    end
    assert_invalid { OctahedralNormal.pack(0.0, 0.0, 1.0, 1) }
    assert_invalid { OctahedralNormal.unpack(0, 16) }
    assert_invalid { OctahedralNormal.pack(Float::NAN, 0.0, 1.0, 8) }
  end

  def test_smallest_three_quaternion_accuracy_and_validation
    quaternions = [
      [0.0, 0.0, 0.0, 1.0],
      [0.0, 0.0, 0.0, -1.0],
      [0.5, 0.5, 0.5, 0.5],
      [0.1, -0.3, 0.7, -0.5],
      [-0.7071, 0.7071, 0.0, 0.0],
      [0.0, 0.0, 0.999, 0.04]
    ]
    expected_packed = [-2_145_384_445, -2_145_384_445, -629_760_604, 491_862_330,
                       -2_145_386_496, -2_027_943_934]
    quaternions.each_with_index do |quaternion, index|
      norm = Math.sqrt(quaternion.sum { |component| component * component })
      packed = SmallestThreeQuaternion.pack(
        quaternion[0] / norm, quaternion[1] / norm,
        quaternion[2] / norm, quaternion[3] / norm
      )
      assert_equal expected_packed[index], packed
      unpacked = SmallestThreeQuaternion.unpack(packed)
      dot = 4.times.sum { |i| unpacked[i] * quaternion[i] }.abs / norm
      assert dot > 0.995, "Quaternion dot too low: #{dot}"
      unpacked_norm = Math.sqrt(unpacked.sum { |component| component * component })
      assert_in_delta 1.0, unpacked_norm, 0.01
    end
    assert_invalid { SmallestThreeQuaternion.pack(0.0, 0.0, 0.0, 0.0) }
    assert_invalid { SmallestThreeQuaternion.pack(Float::NAN, 0.0, 0.0, 1.0) }
  end

  def write_float(output, value)
    raw = [value].pack("g").unpack1("N")
    [24, 16, 8, 0].each { |shift| output.write_byte((raw >> shift) & 0xFF) }
  end

  def read_float(data, offset)
    raw = ((data.getbyte(offset) & 0xFF) << 24) |
          ((data.getbyte(offset + 1) & 0xFF) << 16) |
          ((data.getbyte(offset + 2) & 0xFF) << 8) |
          (data.getbyte(offset + 3) & 0xFF)
    [raw].pack("N").unpack1("g")
  end

  def test_graphics_transform_roundtrips
    quaternions = [
      [0.0, 0.0, 0.0, 1.0],
      [0.2, -0.4, 0.6, 0.66],
      [0.5, 0.5, 0.5, 0.5]
    ]
    quaternion_output = ByteArrayBitOutputStream.new
    quaternions.each { |quaternion| quaternion.each { |value| write_float(quaternion_output, value) } }
    quaternion_bytes = quaternion_output.to_bytes
    quaternion_transform = SmallestThreeQuaternionTransform.new
    assert_kind_of BitStreamTransform, quaternion_transform
    packed_output = ByteArrayBitOutputStream.new
    quaternion_transform.forward(packed_output, ByteArrayBitInputStream.new(quaternion_bytes),
                                 quaternions.length)
    packed = packed_output.to_bytes
    assert_equal quaternions.length * 4, packed.bytesize
    assert_equal [128, 32, 8, 3, 236, 141, 234, 67, 218, 118, 157, 164].pack("C*").b, packed
    restored_output = ByteArrayBitOutputStream.new
    quaternion_transform.inverse(restored_output, ByteArrayBitInputStream.new(packed),
                                 quaternions.length)
    restored = restored_output.to_bytes
    assert_equal quaternion_bytes.bytesize, restored.bytesize
    quaternions.length.times do |q|
      dot_value = 0.0
      4.times do |component|
        offset = (q * 16) + (component * 4)
        dot_value += read_float(quaternion_bytes, offset) * read_float(restored, offset)
      end
      assert dot_value.abs > 0.995
    end

    normals = [
      [0.0, 0.0, 1.0],
      [0.48, -0.64, 0.6],
      [-0.3, 0.4, -0.8660254]
    ]
    normal_output = ByteArrayBitOutputStream.new
    normals.each { |normal| normal.each { |value| write_float(normal_output, value) } }
    normal_bytes = normal_output.to_bytes
    normal_transform = OctahedralNormalTransform.new
    assert_equal 10, normal_transform.bits_per_component
    packed_normals_output = ByteArrayBitOutputStream.new
    normal_transform.forward(packed_normals_output, ByteArrayBitInputStream.new(normal_bytes),
                             normals.length)
    packed_normals = packed_normals_output.to_bytes
    assert_equal normals.length * 4, packed_normals.bytesize
    assert_equal [0, 8, 2, 0, 0, 5, 6, 142, 0, 14, 116, 131].pack("C*").b, packed_normals
    restored_normals_output = ByteArrayBitOutputStream.new
    normal_transform.inverse(restored_normals_output, ByteArrayBitInputStream.new(packed_normals),
                             normals.length)
    restored_normals = restored_normals_output.to_bytes
    assert_equal normal_bytes.bytesize, restored_normals.bytesize
    normals.length.times do |n|
      dot_value = 0.0
      3.times do |component|
        offset = (n * 12) + (component * 4)
        dot_value += read_float(normal_bytes, offset) * read_float(restored_normals, offset)
      end
      assert dot_value > 0.995
    end

    assert_invalid { OctahedralNormalTransform.new(1) }
    assert_invalid { OctahedralNormalTransform.new(16) }
    assert_invalid do
      normal_transform.forward(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new("".b), -1)
    end
    assert_invalid do
      normal_transform.forward(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new("".b), nil)
    end
    assert_invalid do
      quaternion_transform.inverse(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new("".b),
                                   nil)
    end
    assert_equal 8, OctahedralNormalTransform.new(8).bits_per_component
  end

  def test_gaussian_splat_lod_sort_clusters_and_residuals
    splats = [
      GaussianSplatLod::Splat.new([3, 0, 1], [1, 1, 1], 1, 0.5, [1, 2, 3]),
      GaussianSplatLod::Splat.new([0, 0, 0], [2, 2, 2], 2, 0.8, [2, 4, 6]),
      GaussianSplatLod::Splat.new([1, 2, 3], [3, 3, 3], 3, 0.3, [3, 6, 9]),
      GaussianSplatLod::Splat.new([2, 1, 2], [4, 4, 4], 4, 0.9, [4, 8, 12])
    ]
    sorted_splats = GaussianSplatLod.sort_by_morton(splats)
    assert_equal 4, sorted_splats.length
    assert_equal [0.0, 0.0, 0.0], sorted_splats[0].position
    clusters = GaussianSplatLod.build_clusters(splats, 2)
    assert_equal 2, clusters.length
    clusters.each do |cluster|
      assert_equal 2, cluster.child_count
      reconstructed = cluster.reconstruct_child_positions
      children = cluster.children
      maximum_error = 0.0
      children.each_index do |child|
        original_position = children[child].position
        assert_equal 3, reconstructed[child].length
        3.times do |axis|
          maximum_error = [maximum_error,
                           (original_position[axis] - reconstructed[child][axis]).abs].max
        end
      end
      assert_equal 0.0, maximum_error
      assert_equal 3, cluster.position_residuals[0].length
      assert_equal children[0].packed_rotation, cluster.parent.packed_rotation
      expected_parent = 3.times.map do |axis|
        children.sum { |child| child.position[axis] } / children.length
      end
      assert_close cluster.parent.position, expected_parent
    end
    assert_equal [], GaussianSplatLod.build_clusters([], 2)
    assert_equal [], GaussianSplatLod.sort_by_morton([])
    assert_invalid { GaussianSplatLod.sort_by_morton(nil) }
    assert_invalid { GaussianSplatLod.sort_by_morton([nil]) }
    assert_invalid { GaussianSplatLod.build_clusters(nil, 2) }
    assert_invalid { GaussianSplatLod.build_clusters(splats, 0) }
    assert_invalid { GaussianSplatLod::Splat.new([0, 0], [0, 0, 0], 0, 0.5, [0, 0, 0]) }
    assert_invalid { GaussianSplatLod::Splat.new([0, 0, 0], [0, 0], 0, 0.5, [0, 0, 0]) }
    assert_invalid { GaussianSplatLod::Splat.new([0, 0, 0], [0, 0, 0], 0, 0.5, nil) }
    assert_equal [], GaussianSplatLod::Splat.new([0, 0, 0], [1, 1, 1], 0, 0.5, []).spherical_harmonics
    assert_invalid do
      GaussianSplatLod.build_clusters(
        [
          GaussianSplatLod::Splat.new([0, 0, 0], [0, 0, 0], 0, 0.5, [0, 0]),
          GaussianSplatLod::Splat.new([0, 0, 0], [0, 0, 0], 0, 0.5, [0, 0, 0])
        ], 2
      )
    end
  end

  def test_splat_attribute_atlas_wavelet_and_validation
    splats = [
      GaussianSplatLod::Splat.new([1, 2, 3], [0.1, 0.2, 0.3], 1, 0.5, [1, 2, 3]),
      GaussianSplatLod::Splat.new([2, 3, 4], [0.4, 0.5, 0.6], 2, 0.7, [4, 5, 6]),
      GaussianSplatLod::Splat.new([3, 4, 5], [0.7, 0.8, 0.9], 3, 0.9, [7, 8, 9])
    ]
    atlas = SplatAttributeAtlas.from_splats(splats)
    assert_equal 10, atlas.channels
    assert_equal 2, atlas.width
    assert_equal 2, atlas.height
    assert_equal [1.0, 2.0, 3.0, 0.0], atlas.plane(0)
    assert_equal [0.5, 0.7, 0.9, 0.0], atlas.plane(6)
    forward = atlas.wavelet_forward
    inverse = forward.wavelet_inverse
    atlas.channels.times do |channel|
      assert_close inverse.plane(channel), atlas.plane(channel), 0.01
    end
    odd = SplatAttributeAtlas.new(3, 1, 1, [[1.5, -2.25, 3.75]])
    assert_equal odd.plane(0), odd.wavelet_forward.plane(0)
    empty_atlas = SplatAttributeAtlas.from_splats([])
    assert_equal 1, empty_atlas.width
    assert_equal 1, empty_atlas.height
    assert_equal 10, empty_atlas.channels
    assert_equal [0.0], empty_atlas.plane(0)
    assert_invalid { SplatAttributeAtlas.from_splats(nil) }
    assert_invalid { SplatAttributeAtlas.new(0, 1, 1, [[0.0]]) }
    assert_invalid { SplatAttributeAtlas.new(1, 1, 0, []) }
    assert_invalid { SplatAttributeAtlas.new(1, 1, 1, nil) }
    assert_invalid { SplatAttributeAtlas.new(1, 1, 1, [nil]) }
    assert_invalid { SplatAttributeAtlas.new(1, 1, 1, [[1.0, 2.0]]) }
    assert_raises(IndexOutOfBoundsError) { atlas.plane(-1) }
    assert_raises(IndexOutOfBoundsError) { atlas.plane(10) }
  end

  def test_pose_space_deformation_and_validation
    identity = PoseSpaceDeformation.identity
    assert_close PoseSpaceDeformation.transform_point(identity, 2, 3, 4), [2.0, 3.0, 4.0]
    translation = [
      1.0, 0.0, 0.0, 10.0,
      0.0, 1.0, 0.0, 20.0,
      0.0, 0.0, 1.0, 30.0,
      0.0, 0.0, 0.0, 1.0
    ]
    mixed = PoseSpaceDeformation.blend_matrices([identity, translation], [0.5, 0.5])
    assert_in_delta 6.0, PoseSpaceDeformation.transform_point(mixed, 1, 1, 1)[0], 1.0e-5
    assert_in_delta 11.0, PoseSpaceDeformation.transform_point(mixed, 1, 1, 1)[1], 1.0e-5
    assert_in_delta 16.0, PoseSpaceDeformation.transform_point(mixed, 1, 1, 1)[2], 1.0e-5
    assert_invalid { PoseSpaceDeformation.blend_matrices(nil, []) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([], []) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([identity], []) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([[0.0] * 3], [1.0]) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([identity], [-1.0]) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([identity], [0.0]) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([identity], [Float::NAN]) }
    assert_invalid { PoseSpaceDeformation.blend_matrices([[Float::INFINITY] + ([0.0] * 15)], [1.0]) }
    assert_invalid { PoseSpaceDeformation.transform_point(nil, 0, 0, 0) }
    assert_invalid { PoseSpaceDeformation.transform_point([0.0] * 3, 0, 0, 0) }
    assert_invalid { PoseSpaceDeformation.transform_point([0.0] * 16, 0, 0, 0) }
  end

  def test_quaternion_spline_slerp
    identity = [0.0, 0.0, 0.0, 1.0]
    rotation = [0.0, Math.sin(Math::PI / 4.0), 0.0, Math.cos(Math::PI / 4.0)]
    assert_close QuaternionSpline.slerp(identity, rotation, 0.0), identity, 1.0e-5
    assert_close QuaternionSpline.slerp(identity, rotation, 1.0), rotation, 1.0e-5
    halfway = QuaternionSpline.slerp(identity, rotation, 0.5)
    norm = Math.sqrt(halfway.sum { |component| component * component })
    assert_in_delta 1.0, norm, 1.0e-5
    assert halfway[1] > 0.0 && halfway[3] > 0.0
    negated = [0.0, -rotation[1], 0.0, -rotation[3]]
    same_arc = QuaternionSpline.slerp(identity, negated, 0.5)
    assert_in_delta halfway[1], same_arc[1], 1.0e-5
    assert_in_delta halfway[3], same_arc[3], 1.0e-5
    assert_invalid { QuaternionSpline.slerp(nil, rotation, 0.5) }
    assert_invalid { QuaternionSpline.slerp(identity, [0.0, 0.0, 0.0], 0.5) }
    assert_invalid { QuaternionSpline.slerp(identity, rotation, -0.1) }
    assert_invalid { QuaternionSpline.slerp(identity, rotation, 1.1) }
    assert_invalid { QuaternionSpline.slerp([0.0, 0.0, 0.0, 0.0], rotation, 0.5) }
    assert_invalid { QuaternionSpline.slerp(identity, rotation, Float::NAN) }
  end

  def test_spherical_harmonic_probe_evaluate_and_validation
    dc = [1.0] + ([0.0] * 8)
    constant_probe = SphericalHarmonicProbe.new(dc)
    assert_in_delta 0.28209479177387814, constant_probe.evaluate(0.0, 0.0, 1.0), 1.0e-12
    directional = [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    probe = SphericalHarmonicProbe.new(directional)
    along_x = probe.evaluate(1.0, 0.0, 0.0)
    opposite = probe.evaluate(-1.0, 0.0, 0.0)
    assert_in_delta(-along_x, opposite, 1.0e-12)
    assert along_x > 0.0
    assert_invalid { SphericalHarmonicProbe.new(nil) }
    assert_invalid { SphericalHarmonicProbe.new([0.0] * 8) }
    assert_invalid { SphericalHarmonicProbe.new([Float::NAN] + ([0.0] * 8)) }
    assert_invalid { probe.evaluate(Float::NAN, 0.0, 0.0) }
    assert_invalid { probe.evaluate(0.0, 0.0, 0.0) }
  end

  def test_texture_block_transcoder_roundtrip_and_validation
    selectors = Array.new(16) { |index| index % 4 }
    block = TextureBlockTranscoder.new(0xF800, 0x07E0, selectors)
    assert_equal 0xF800, block.endpoint0
    assert_equal 0x07E0, block.endpoint1
    assert_equal selectors, block.selectors
    assert_equal 1, TextureBlockTranscoder::Format::BC7
    assert_equal 2, TextureBlockTranscoder::Format::ASTC
    assert_equal 3, TextureBlockTranscoder::Format::ETC2
    [1, 2, 3].each do |format_value|
      payload = block.transcode(format_value)
      assert_equal 9, payload.bytesize
      assert_equal format_value, payload.getbyte(0)
      restored = TextureBlockTranscoder.from_transcoded(payload)
      assert_equal block.endpoint0, restored.endpoint0
      assert_equal block.endpoint1, restored.endpoint1
      assert_equal selectors, restored.selectors
    end
    known = block.transcode(1)
    assert_equal [1, 0xF8, 0x00, 0x07, 0xE0].pack("C*").b, known.byteslice(0, 5)
    packed = 0
    selectors.each_with_index { |selector, index| packed |= selector << (index * 2) }
    assert_equal [packed].pack("N").b, known.byteslice(5, 4)
    assert_invalid { TextureBlockTranscoder.new(0x10000, 0, selectors) }
    assert_invalid { TextureBlockTranscoder.new(0, -1, selectors) }
    assert_invalid { TextureBlockTranscoder.new(0, 0, nil) }
    assert_invalid { TextureBlockTranscoder.new(0, 0, [0] * 15) }
    assert_invalid { TextureBlockTranscoder.new(0, 0, [4] + ([0] * 15)) }
    assert_invalid { block.transcode(nil) }
    assert_invalid { TextureBlockTranscoder.from_transcoded(nil) }
    assert_invalid { TextureBlockTranscoder.from_transcoded("\x00".b * 8) }
    assert_invalid { TextureBlockTranscoder.from_transcoded([9, 0, 0, 0, 0, 0, 0, 0, 0].pack("C*")) }
  end

  def test_virtual_texture_mip_delta_roundtrip_and_validation
    parent = "\x01\x02\x03\x04".b
    child = "\x01\x05\x03\x06".b
    delta = VirtualTextureMipDelta.delta(parent, child)
    assert_equal child, VirtualTextureMipDelta.apply(parent, delta)
    assert_equal parent, VirtualTextureMipDelta.apply(child, delta)
    assert_equal "".b, VirtualTextureMipDelta.delta("".b, "".b)
    assert_invalid { VirtualTextureMipDelta.delta(nil, child) }
    assert_invalid { VirtualTextureMipDelta.delta(parent, nil) }
    assert_invalid { VirtualTextureMipDelta.delta(parent, "\x00\x00".b) }
    assert_invalid { VirtualTextureMipDelta.apply(parent, nil) }
    assert_invalid { VirtualTextureMipDelta.apply(nil, child) }
    assert_invalid { VirtualTextureMipDelta.apply(parent, "\x00\x00\x00".b) }
  end

  # ------------------------------------------------------------------- Video

  def test_film_grain_side_channel_determinism_and_validation
    grain = FilmGrainSideChannel.new(100, 64, 42)
    assert_equal 100, grain.intensity
    assert_equal 64, grain.correlation
    assert_equal 42, grain.seed
    first = grain.generate(16)
    assert_equal [145, 120, 117, 144, 153, 142, 135, 151], first[0, 8]
    assert_equal first, grain.generate(16)
    assert_equal 16, first.length
    assert first.all? { |sample| sample >= 0 && sample <= 255 }
    silent = FilmGrainSideChannel.new(0, 64, 1).generate(4)
    assert_equal [128, 128, 128, 128], silent
    assert_equal [], grain.generate(0)
    assert_equal FilmGrainSideChannel.new(100, 64, 0).generate(8),
                 FilmGrainSideChannel.new(100, 64, Mix64Util::GAMMA).generate(8)
    refute_equal FilmGrainSideChannel.new(10, 20, 0).generate(4),
                 FilmGrainSideChannel.new(10, 20, 1).generate(4)
    assert_invalid { FilmGrainSideChannel.new(-1, 0, 0) }
    assert_invalid { FilmGrainSideChannel.new(256, 0, 0) }
    assert_invalid { FilmGrainSideChannel.new(0, -1, 0) }
    assert_invalid { FilmGrainSideChannel.new(0, 256, 0) }
    assert_invalid { grain.generate(-1) }
  end

  def test_latent_temporal_conditioner_and_refresh
    frames = Array.new(32, 0)
    16.times do |frame|
      frames[frame * 2] = frame * 100
      frames[(frame * 2) + 1] = frame * -50
    end
    latent = LatentTemporalConditioner.downsample8(frames, 2)
    assert_equal [350, -175, 1150, -575], latent
    expanded = LatentTemporalConditioner.upsample8(latent, 16, 2)
    assert_equal frames.length, expanded.length
    16.times do |frame|
      assert_equal latent[(frame / 8) * 2], expanded[frame * 2]
    end
    clamped = LatentTemporalConditioner.upsample8([70_000, -70_000], 8, 2)
    assert_equal 32_767, clamped[0]
    assert_equal(-32_768, clamped[1])
    assert_equal [], LatentTemporalConditioner.upsample8(latent, 0, 2)
    rounding = [1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8]
    assert_equal 5, LatentTemporalConditioner.downsample8(rounding, 2)[0]
    inter = [1, 1, 2, 2, 3, 3]
    intra = [9, 9, 8, 8, 7, 7]
    assert_equal [9, 9, 2, 2, 7, 7],
                 LatentTemporalConditioner.blend_refresh(inter, intra, 2, [true, false, true])
    assert_invalid { LatentTemporalConditioner.downsample8(nil, 2) }
    assert_invalid { LatentTemporalConditioner.downsample8([0] * 3, 2) }
    assert_invalid { LatentTemporalConditioner.downsample8(frames, 0) }
    assert_invalid { LatentTemporalConditioner.upsample8(nil, 8, 2) }
    assert_invalid { LatentTemporalConditioner.upsample8([0, 0], 8, 0) }
    assert_invalid { LatentTemporalConditioner.upsample8([], 8, 2) }
    assert_invalid { LatentTemporalConditioner.blend_refresh(nil, intra, 2, [true, false, true]) }
    assert_invalid { LatentTemporalConditioner.blend_refresh(inter, [0, 0], 2, [true, false, true]) }
    assert_invalid { LatentTemporalConditioner.blend_refresh(inter, intra, 2, [true, false]) }
  end

  # ------------------------------------------------------------------- Audio

  def test_factorized_rvq_quantize_reconstruct_and_validation
    codebooks = [
      [[1.0, 0.0], [0.0, 1.0]],
      [[0.5, 0.5], [-0.5, 0.5]]
    ]
    result = FactorizedRvq.quantize([1.25, 0.75], codebooks)
    assert_equal [0, 0], result.indices
    assert_close result.reconstruction, [1.5, 0.5]
    assert_close FactorizedRvq.reconstruct(result.indices, codebooks), result.reconstruction
    exact = FactorizedRvq.quantize([1.0, 0.0], codebooks)
    assert_equal [0, FactorizedRvq::SKIP], exact.indices
    assert_close exact.reconstruction, [1.0, 0.0]
    assert_close FactorizedRvq.reconstruct(exact.indices, codebooks), exact.reconstruction
    zero = FactorizedRvq.quantize([0.0, 0.0], codebooks)
    assert_equal [FactorizedRvq::SKIP, FactorizedRvq::SKIP], zero.indices
    assert_close zero.reconstruction, [0.0, 0.0]
    assert_close FactorizedRvq.normalize([3.0, 4.0]), [0.6, 0.8]
    assert_invalid { FactorizedRvq.normalize(nil) }
    assert_invalid { FactorizedRvq.normalize([0.0, 0.0]) }
    assert_invalid { FactorizedRvq.normalize([Float::NAN]) }
    assert_invalid { FactorizedRvq.quantize(nil, codebooks) }
    assert_invalid { FactorizedRvq.quantize([], codebooks) }
    assert_invalid { FactorizedRvq.quantize([0.0, 0.0], nil) }
    assert_invalid { FactorizedRvq.quantize([0.0, 0.0], []) }
    assert_invalid { FactorizedRvq.quantize([0.0, 0.0], [nil]) }
    assert_invalid { FactorizedRvq.quantize([0.0, 0.0], [[]]) }
    assert_invalid { FactorizedRvq.quantize([0.0, 0.0], [[[1.0]]]) }
    assert_invalid { FactorizedRvq.quantize([0.0, 0.0], [[[Float::NAN, 0.0]]]) }
    assert_invalid { FactorizedRvq.quantize([Float::NAN, 0.0], codebooks) }
    assert_invalid { FactorizedRvq.reconstruct(nil, codebooks) }
    assert_invalid { FactorizedRvq.reconstruct([1], codebooks) }
    assert_invalid { FactorizedRvq.reconstruct([2, 0], codebooks) }
    assert_invalid { FactorizedRvq.reconstruct([0, 0], [nil, nil]) }
    assert_invalid { FactorizedRvq.reconstruct([], []) }
  end

  def test_semantic_audio_rvq_framing_and_reconstruction
    semantic = [[1.0, 0.0], [0.0, 1.0]]
    scales = [
      [[[0.5, 0.5]]],
      [[[0.25, 0.25]]]
    ]
    vector = [1.75, 0.75]
    frame = SemanticAudioRvq.quantize_frame(vector, semantic, scales)
    assert_equal 2, frame.dimension
    assert_equal 0, frame.semantic_index
    assert_equal [0], frame.scale_indices[0]
    assert_equal [0], frame.scale_indices[1]
    prefixes = SemanticAudioRvq.progressive_reconstruction(frame, semantic, scales)
    assert_equal 3, prefixes.length
    assert_close prefixes[0], [1.0, 0.0]
    assert_close prefixes[1], [1.5, 0.5]
    assert_close prefixes[2], [1.75, 0.75]
    assert_close SemanticAudioRvq.reconstruct(frame, semantic, scales), vector
    output = ByteArrayBitOutputStream.new
    SemanticAudioRvq.write_frame(output, frame)
    decoded = SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal frame, decoded
    assert_close SemanticAudioRvq.reconstruct(decoded, semantic, scales), vector
    exact = SemanticAudioRvq.quantize_frame([1.0, 0.0], semantic, scales)
    assert_equal [FactorizedRvq::SKIP], exact.scale_indices[0]
    assert_equal [FactorizedRvq::SKIP], exact.scale_indices[1]
    assert_close SemanticAudioRvq.reconstruct(exact, semantic, scales), [1.0, 0.0]
    output = ByteArrayBitOutputStream.new
    SemanticAudioRvq.write_frame(output, exact)
    decoded_exact = SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal FactorizedRvq::SKIP, decoded_exact.scale_indices[0][0]
    assert_equal FactorizedRvq::SKIP, decoded_exact.scale_indices[1][0]

    assert_invalid { SemanticAudioRvq.quantize_frame(nil, semantic, scales) }
    assert_invalid { SemanticAudioRvq.quantize_frame([], semantic, scales) }
    assert_invalid { SemanticAudioRvq.quantize_frame([Float::NAN, 0.0], semantic, scales) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, nil, scales) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, [], scales) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, [[1.0, 0.0, 0.0]], scales) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, semantic, nil) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, semantic, [nil]) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, semantic, [[]]) }
    assert_invalid { SemanticAudioRvq.quantize_frame(vector, semantic, [[nil]]) }
    assert_invalid { SemanticAudioRvq.reconstruct(nil, semantic, scales) }
    assert_invalid do
      SemanticAudioRvq.reconstruct(SemanticAudioRvq::Frame.new(2, 2, [[0], [0]]), semantic, scales)
    end
    assert_close SemanticAudioRvq.reconstruct(SemanticAudioRvq::Frame.new(2, 0, [[0]]),
                                              semantic, scales), [1.5, 0.5], 0.0
    assert_invalid do
      SemanticAudioRvq.reconstruct(SemanticAudioRvq::Frame.new(2, 0, [[0], [0], [0]]),
                                   semantic, scales)
    end
    assert_invalid { SemanticAudioRvq.write_frame(nil, frame) }
    assert_invalid { SemanticAudioRvq.write_frame(ByteArrayBitOutputStream.new, nil) }
    assert_invalid { SemanticAudioRvq.read_frame(nil) }
    assert_equal 65_535, SemanticAudioRvq::SKIP_TOKEN
    assert_invalid { SemanticAudioRvq::Frame.new(0, 0, []) }
    assert_invalid { SemanticAudioRvq::Frame.new(2, -1, []) }
    assert_invalid { SemanticAudioRvq::Frame.new(2, 0, nil) }
    assert_invalid { SemanticAudioRvq::Frame.new(2, 0, [nil]) }
    assert_invalid { SemanticAudioRvq::Frame.new(2, 0, [[65_535]]) }
  end

  def test_semantic_audio_rvq_progressive_hint_quality_layers
    semantic = [[1.0, 0.0], [0.0, 1.0]]
    scales = [
      [[[0.5, 0.5]]],
      [[[0.25, 0.25]]]
    ]
    vector = [1.75, 0.75]
    full = SemanticAudioRvq.quantize_frame(vector, semantic, scales)
    all_prefixes = SemanticAudioRvq.progressive_reconstruction(full, semantic, scales)
    semantic_only = ProgressiveHint.new(2, nil, 0)
    semantic_prefixes = SemanticAudioRvq.progressive_reconstruction(
      full, semantic, scales, semantic_only
    )
    assert_equal 1, semantic_prefixes.length
    assert_close semantic_prefixes[0], all_prefixes[0], 0.0
    assert_close SemanticAudioRvq.reconstruct(full, semantic, scales, semantic_only),
                 all_prefixes[0], 0.0
    first_scale = ProgressiveHint.new(2, nil, 1)
    first_scale_prefixes = SemanticAudioRvq.progressive_reconstruction(
      full, semantic, scales, first_scale
    )
    assert_equal 2, first_scale_prefixes.length
    assert_close first_scale_prefixes[1], all_prefixes[1], 0.0
    assert_close SemanticAudioRvq.reconstruct(full, semantic, scales, first_scale),
                 all_prefixes[1], 0.0
    output = ByteArrayBitOutputStream.new
    SemanticAudioRvq.write_frame(output, full)
    full_bytes = output.to_bytes
    prefix = SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new(full_bytes), first_scale)
    assert_equal 1, prefix.scale_indices.length
    assert_equal [0], prefix.scale_indices[0]
    assert_close SemanticAudioRvq.reconstruct(prefix, semantic, scales, first_scale),
                 all_prefixes[1], 0.0
    output = ByteArrayBitOutputStream.new
    SemanticAudioRvq.write_frame(output, full, first_scale)
    written_prefix = SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal 1, written_prefix.scale_indices.length
    assert_close SemanticAudioRvq.reconstruct(written_prefix, semantic, scales),
                 all_prefixes[1], 0.0
    output = ByteArrayBitOutputStream.new
    SemanticAudioRvq.write_frame(output, full, semantic_only)
    semantic_frame = SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new(output.to_bytes))
    assert_equal [], semantic_frame.scale_indices
    assert_close SemanticAudioRvq.reconstruct(semantic_frame, semantic, scales),
                 all_prefixes[0], 0.0
    assert_invalid { SemanticAudioRvq.progressive_reconstruction(full, semantic, scales, nil) }
    assert_invalid { SemanticAudioRvq.reconstruct(full, semantic, scales, nil) }
    assert_invalid { SemanticAudioRvq.write_frame(ByteArrayBitOutputStream.new, full, nil) }
    assert_invalid { SemanticAudioRvq.read_frame(ByteArrayBitInputStream.new("".b), nil) }
  end

  def test_sinusoidal_vocoder_analysis_synthesis_and_framing
    sample_rate = 8000
    frame_length = 256
    frequencies = [14.0 * sample_rate / frame_length,
                   35.0 * sample_rate / frame_length,
                   54.0 * sample_rate / frame_length]
    amplitudes = [12_000.0, 6000.0, 3000.0]
    phases = [0.3, -0.7, 1.1]
    samples = Array.new(frame_length) do |sample|
      value = 0.0
      frequencies.each_index do |tone|
        value += amplitudes[tone] * Math.sin(
          (2.0 * Math::PI * frequencies[tone] * sample / sample_rate) + phases[tone]
        )
      end
      (value + 0.5).floor
    end
    frame = SinusoidalVocoder.analyze(samples, sample_rate, frequencies.length)
    assert_equal frame_length, frame.sample_count
    assert_equal sample_rate, frame.sample_rate
    assert_equal frequencies.length, frame.sinusoids.length
    matched = Array.new(frequencies.length, false)
    frame.sinusoids.each do |sinusoid|
      frequencies.each_index do |tone|
        next if matched[tone] || (sinusoid.frequency_hz - frequencies[tone]).abs >= 1.0

        matched[tone] = true
        assert_in_delta amplitudes[tone], sinusoid.amplitude, 50.0
        break
      end
    end
    assert matched.all?
    synthesized = SinusoidalVocoder.synthesize(frame)
    assert snr(samples, synthesized) > 25.0
    output = ByteArrayBitOutputStream.new
    SinusoidalVocoder.encode_to(output, frame)
    encoded = output.to_bytes
    decoded = SinusoidalVocoder.decode_from(ByteArrayBitInputStream.new(encoded))
    assert_equal frame.sample_rate, decoded.sample_rate
    assert_equal frame.sample_count, decoded.sample_count
    assert_equal frame.sinusoids.length, decoded.sinusoids.length
    decoded_samples = SinusoidalVocoder.synthesize(decoded)
    assert snr(samples, decoded_samples) > 20.0
    frame.sinusoids.each_index do |tone|
      assert_in_delta frame.sinusoids[tone].frequency_hz,
                      decoded.sinusoids[tone].frequency_hz, 0.11
    end
    assert_invalid { SinusoidalVocoder.analyze(nil, 8000, 3) }
    assert_invalid { SinusoidalVocoder.analyze([], 8000, 3) }
    assert_invalid { SinusoidalVocoder.analyze([0] * 32, 0, 3) }
    assert_invalid { SinusoidalVocoder.analyze([0] * 32, 8000, 0) }
    assert_invalid { SinusoidalVocoder.analyze([0] * 32, 8000, 65) }
    assert_invalid { SinusoidalVocoder.analyze([0] * 4, 8000, 4) }
    assert_invalid { SinusoidalVocoder.synthesize(nil) }
    assert_invalid { SinusoidalVocoder.encode_to(nil, frame) }
    assert_invalid { SinusoidalVocoder.encode_to(ByteArrayBitOutputStream.new, nil) }
    assert_invalid { SinusoidalVocoder.decode_from(nil) }
    assert_invalid { SinusoidalVocoder::Sinusoid.new(-1.0, 10.0, 0.0) }
    assert_invalid { SinusoidalVocoder::Sinusoid.new(1.0, -1.0, 0.0) }
    assert_invalid { SinusoidalVocoder::Sinusoid.new(1.0, 1.0, Float::NAN) }
    assert_invalid { SinusoidalVocoder::Frame.new(0, 128, []) }
    assert_invalid { SinusoidalVocoder::Frame.new(1_000_001, 128, []) }
    assert_invalid { SinusoidalVocoder::Frame.new(8000, 0, []) }
    assert_invalid { SinusoidalVocoder::Frame.new(8000, 128, [nil]) }
    assert_invalid do
      SinusoidalVocoder::Frame.new(8000, 128,
                                   [SinusoidalVocoder::Sinusoid.new(1.0, 1.0, 0.0)] * 65)
    end
    assert_invalid do
      SinusoidalVocoder.encode_to(
        ByteArrayBitOutputStream.new,
        SinusoidalVocoder::Frame.new(
          8000, 128, [SinusoidalVocoder::Sinusoid.new(1.0, 1.0e9, 0.0)]
        )
      )
    end
  end

  # ------------------------------------------------------------------- Radio

  def test_aprs_base91_roundtrip_and_validation
    assert_equal "!!!!", AprsBase91.encode(0, 4)
    assert_equal 0, AprsBase91.decode("!!!!")
    [1, 90, 91, 123_456, 753_570].each do |value|
      encoded = AprsBase91.encode(value, 4)
      assert_equal 4, encoded.length
      assert_equal value, AprsBase91.decode(encoded)
      assert encoded.getbyte(0) >= 33 && encoded.getbyte(0) <= 123
    end
    assert_equal 123_456_789, AprsBase91.decode(AprsBase91.encode(123_456_789, 9))
    assert_equal 0, AprsBase91.decode("!!!!!")
    assert_invalid { AprsBase91.encode(-1, 4) }
    assert_invalid { AprsBase91.encode(0, 0) }
    assert_invalid { AprsBase91.encode(0, 11) }
    assert_invalid { AprsBase91.encode(91 * 91, 2) }
    assert_invalid { AprsBase91.encode(0, 10) }
    assert_invalid { AprsBase91.decode(nil) }
    assert_invalid { AprsBase91.decode("") }
    assert_invalid { AprsBase91.decode("!" * 11) }
    assert_invalid { AprsBase91.decode("!!!! ") }
  end

  def published_cq_payload
    message = [0x00, 0x00, 0x00, 0x20, 0x4D, 0xEF, 0x1A, 0x8A, 0x19, 0x88]
    Array.new(Ft8CrcFrame::PAYLOAD_BITS) do |bit|
      (((message[bit / 8] & 0xFF) >> (7 - (bit % 8))) & 1) != 0
    end
  end

  def test_ft8_crc_frame_published_cq_and_validation
    payload = published_cq_payload
    assert_equal 0xB2E, Ft8CrcFrame.compute_crc(payload)
    message = Ft8CrcFrame.append_crc(payload)
    assert_equal Ft8CrcFrame::MESSAGE_BITS, message.length
    crc = 0
    (Ft8CrcFrame::PAYLOAD_BITS...Ft8CrcFrame::MESSAGE_BITS).each do |bit|
      crc = (crc << 1) | (message[bit].true? ? 1 : 0)
    end
    assert_equal 0xB2E, crc
    assert Ft8CrcFrame.verify(message)

    payload_bits = Array.new(Ft8CrcFrame::PAYLOAD_BITS) { |bit| ((bit * 37) % 5).zero? }
    crc_value = Ft8CrcFrame.compute_crc(payload_bits)
    assert crc_value >= 0 && crc_value < (1 << Ft8CrcFrame::CRC_BITS)
    message = Ft8CrcFrame.append_crc(payload_bits)
    assert_equal payload_bits, to_bools(message[0, Ft8CrcFrame::PAYLOAD_BITS])
    assert Ft8CrcFrame.verify(message)
    message[3] = !message[3].true? ? Bit::TRUE : Bit::FALSE
    refute Ft8CrcFrame.verify(message)
    assert_invalid { Ft8CrcFrame.compute_crc(nil) }
    assert_invalid { Ft8CrcFrame.compute_crc([false] * 76) }
    assert_invalid { Ft8CrcFrame.append_crc([false] * 76) }
    assert_invalid { Ft8CrcFrame.verify(nil) }
    assert_invalid { Ft8CrcFrame.verify([false] * 90) }
  end

  def test_ft8_ldpc_parity_known_vectors_and_validation
    message = Array.new(Ft8Ldpc::MESSAGE_BITS) { |bit| ((bit * 37) % 5).zero? }
    parity = Ft8Ldpc.parity_bits(message)
    assert_equal Ft8Ldpc::PARITY_BITS, parity.length
    assert_equal [0x0A, 0xD6, 0xC3, 0x50, 0x87, 0x6A, 0xB6, 0xCF, 0x10, 0x75, 0xE0].pack("C*").b,
                 pack_bools(parity)
    codeword = Ft8Ldpc.encode(message)
    assert_equal Ft8Ldpc::CODEWORD_BITS, codeword.length
    assert_equal message, to_bools(codeword[0, Ft8Ldpc::MESSAGE_BITS])
    assert_equal parity, codeword[Ft8Ldpc::MESSAGE_BITS, Ft8Ldpc::PARITY_BITS]
    assert Ft8Ldpc.verify(codeword)
    codeword[173] = codeword[173].true? ? Bit::FALSE : Bit::TRUE
    refute Ft8Ldpc.verify(codeword)
    all_zero = Array.new(Ft8Ldpc::MESSAGE_BITS, false)
    zero_codeword = Ft8Ldpc.encode(all_zero)
    assert Ft8Ldpc.verify(zero_codeword)
    refute Ft8Ldpc.parity_bits(all_zero).any?(&:true?)
    assert_invalid { Ft8Ldpc.parity_bits(nil) }
    assert_invalid { Ft8Ldpc.parity_bits([false] * 90) }
    assert_invalid { Ft8Ldpc.encode([false] * 92) }
    assert_invalid { Ft8Ldpc.verify(nil) }
    assert_invalid { Ft8Ldpc.verify([false] * 173) }

    payload = published_cq_payload
    codeword = Ft8Ldpc.encode(Ft8CrcFrame.append_crc(payload))
    assert Ft8Ldpc.verify(codeword)
    parity = codeword[Ft8Ldpc::MESSAGE_BITS, Ft8Ldpc::PARITY_BITS]
    assert_equal [0xA8, 0x24, 0x6F, 0x0F, 0x03, 0xA5, 0xBE, 0x9A, 0x42, 0x94, 0xC0].pack("C*").b,
                 pack_bools(parity)
    chain_payload = Array.new(Ft8CrcFrame::PAYLOAD_BITS) { |bit| ((bit * 13) % 7).zero? }
    message = Ft8CrcFrame.append_crc(chain_payload)
    assert Ft8Ldpc.verify(Ft8Ldpc.encode(message))
    assert Ft8CrcFrame.verify(message)
  end

  def test_xor_fountain_codec_partial_decode_and_hint_errors
    data = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].pack("C*").b
    symbols = XorFountainCodec.encode(data, 4, 4, 7)
    decoder = XorFountainCodec::Decoder.new(3, 4)
    assert_equal 3, decoder.block_count
    assert_equal 4, decoder.block_size
    refute decoder.complete?
    assert decoder.add_symbol(symbols[0])
    assert decoder.add_symbol(symbols[1])
    partial = decoder.decode_partial
    assert_equal 3, partial.length
    assert_equal symbols[0].data, partial[0]
    assert_equal symbols[1].data, partial[1]
    assert_nil partial[2]
    assert decoder.add_symbol(symbols[2])
    complete = decoder.decode_partial
    assert complete.all? { |block| !block.nil? }
    assert_equal data, decoder.decode(data.bytesize)
    assert_invalid { XorFountainCodec::Hint.new(0, data.bytesize, 10, 1) }
    assert_invalid { XorFountainCodec::Hint.new(4, 0, 10, 1) }
    assert_invalid { XorFountainCodec::Hint.new(4, data.bytesize, 2, 1) }
  end

  def test_xor_fountain_codec_systematic_lt_and_validation
    data = (0...1000).map { |index| (index * 31 + 7) & 0xFF }.pack("C*").b
    block_size = 64
    block_count = (data.bytesize + block_size - 1) / block_size
    symbols = XorFountainCodec.encode(data, block_size, block_count * 5, 12_345)
    assert_equal block_count * 5, symbols.length
    systematic = XorFountainCodec::Decoder.new(block_count, block_size)
    block_count.times { |index| assert systematic.add_symbol(symbols[index]) }
    assert systematic.complete?
    assert_equal block_count, systematic.rank
    assert_equal data, systematic.decode(data.bytesize)
    lt = XorFountainCodec::Decoder.new(block_count, block_size)
    (block_count...symbols.length).each { |index| lt.add_symbol(symbols[index]) }
    assert lt.complete?
    assert_equal data, lt.decode(data.bytesize)
    subset = XorFountainCodec.subset_for_symbol(block_count, 9999)
    selected = subset.count(true)
    assert selected >= 1 && selected <= block_count
    assert_equal [false, true, false], XorFountainCodec.subset_for_symbol(3, 1)
    symbols.each { |symbol| assert symbol.seed >= 0 }
    duplicate_decoder = XorFountainCodec::Decoder.new(2, 4)
    small_symbols = XorFountainCodec.encode([1, 2, 3, 4, 5].pack("C*").b, 4, 4, 7)
    assert duplicate_decoder.add_symbol(small_symbols[0])
    rank = duplicate_decoder.rank
    refute duplicate_decoder.add_symbol(small_symbols[0])
    assert_equal rank, duplicate_decoder.rank
    assert_invalid { XorFountainCodec.encode(nil, 8, 2, 1) }
    assert_invalid { XorFountainCodec.encode("".b, 8, 2, 1) }
    assert_invalid { XorFountainCodec.encode(data, 0, 2, 1) }
    assert_invalid { XorFountainCodec.encode(data, block_size, block_count - 1, 1) }
    assert_invalid { XorFountainCodec.subset_for_symbol(0, 1) }
    assert_invalid { XorFountainCodec::Decoder.new(0, 4) }
    assert_invalid { XorFountainCodec::Decoder.new(1, 0) }
    assert_invalid { XorFountainCodec::Symbol.new(0, nil) }
    incomplete = XorFountainCodec::Decoder.new(2, 4)
    assert_raises(InvalidStateError) { incomplete.decode }
    assert_invalid { incomplete.add_symbol(nil) }
    assert_invalid { incomplete.add_symbol(XorFountainCodec::Symbol.new(0, "\x00\x00\x00".b)) }
    assert_invalid { XorFountainCodec::Decoder.new(1, 2).decode(3) }
    conflicting = XorFountainCodec::Decoder.new(1, 2)
    assert conflicting.add_symbol(XorFountainCodec::Symbol.new(0, "\x01\x02".b))
    assert_invalid { conflicting.add_symbol(XorFountainCodec::Symbol.new(5, "\x03\x04".b)) }
    assert_invalid { conflicting.decode(-1) }
  end

  def test_xor_fountain_codec_erasure_recovery_and_stream_codec
    data = (0...1500).map { |index| (index * 17 + 11) & 0xFF }.pack("C*").b
    block_size = 48
    block_count = (data.bytesize + block_size - 1) / block_size
    symbols = XorFountainCodec.encode(data, block_size, block_count * 8, 0xCAFEBABE)
    decoder = XorFountainCodec::Decoder.new(block_count, block_size)
    symbols.each_with_index do |symbol, index|
      next if (index % 10) < 3

      decoder.add_symbol(symbol)
    end
    assert decoder.complete?
    assert_equal block_count, decoder.rank
    assert_equal data, decoder.decode(data.bytesize)

    rng = Random.new(0x5EED)
    symbols = XorFountainCodec.encode(data, block_size, block_count * 8, 12_345)
    randomized = XorFountainCodec::Decoder.new(block_count, block_size)
    symbols.each do |symbol|
      next if rng.rand(10) < 5

      randomized.add_symbol(symbol)
    end
    assert randomized.complete?
    assert_equal data, randomized.decode_with_length(data.bytesize)

    stream_data = (0...1500).map { |index| (index * 31 + 7) & 0xFF }.pack("C*").b
    hint = XorFountainCodec::Hint.new(64, stream_data.bytesize, 25 * 5, 12_345)
    codec = XorFountainCodec::StreamCodec.new
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(stream_data), hint)
    encoded = output.to_bytes
    assert_equal "DCPFOUNT".b, encoded.byteslice(0, 8)
    assert_equal 1, encoded.getbyte(8)
    decoded_output = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(encoded), decoded_output, hint)
    assert_equal stream_data, decoded_output.to_bytes
    bad_magic = encoded.dup
    bad_magic.setbyte(0, "X".ord)
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new(bad_magic),
                        ByteArrayBitOutputStream.new, hint)
    end
    bad_version = encoded.dup
    bad_version.setbyte(8, 2)
    assert_invalid do
      codec.decode_from(ByteArrayBitInputStream.new(bad_version),
                        ByteArrayBitOutputStream.new, hint)
    end
    assert_invalid { codec.encode_to(nil, ByteArrayBitInputStream.new(stream_data), hint) }
    assert_invalid { codec.encode_to(ByteArrayBitOutputStream.new, nil, hint) }
    assert_invalid { codec.encode_to(ByteArrayBitOutputStream.new, ByteArrayBitInputStream.new(stream_data), nil) }
    assert_invalid { codec.decode_from(nil, ByteArrayBitOutputStream.new, hint) }
    assert_invalid { codec.decode_from(ByteArrayBitInputStream.new(encoded), nil, hint) }
    assert_invalid { codec.decode_from(ByteArrayBitInputStream.new(encoded), ByteArrayBitOutputStream.new, nil) }
  end
end
