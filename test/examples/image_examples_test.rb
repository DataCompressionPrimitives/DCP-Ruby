# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../examples/support"
require_relative "../../examples/png_decoder"
require_relative "../../examples/png_writer"
require_relative "../../examples/png_decoding_example"
require_relative "../../examples/jpeg_encoder"
require_relative "../../examples/jpeg_encoding_example"
require_relative "../../examples/jpeg2000_encoder"
require_relative "../../examples/jpeg2000_example"
require_relative "../../examples/lvq_image_example"

class ImageExamplesTest < Minitest::Test
  include DCP
  include DCP::Examples

  DecodedJpeg = Struct.new(:width, :height, :gray, keyword_init: true)
  JpegComponent = Struct.new(:identifier, :h, :v, :quant_id, keyword_init: true)
  ScanComponent = Struct.new(:comp_index, :dc_id, :ac_id, keyword_init: true)

  class HuffmanTable
    def initialize(counts, values)
      @by_length = Array.new(17) { [] }
      code = 0
      value_index = 0
      (1..16).each do |length|
        counts[length - 1].times do
          symbol = values[value_index]
          value_index += 1
          @by_length[length] << [code, symbol]
          code += 1
        end
        code <<= 1
      end
    end

    def decode(reader)
      code = 0
      (1..16).each do |length|
        code = (code << 1) | reader.read_bit
        @by_length[length].each do |candidate, symbol|
          return symbol if candidate == code
        end
      end
      raise "Invalid JPEG Huffman code."
    end
  end

  class EntropyReader
    def initialize(data, position)
      @data = data
      @position = position
      @current = 0
      @bits_left = 0
    end

    def read_bit
      if @bits_left.zero?
        @current = read_entropy_byte
        @bits_left = 8
      end
      bit = (@current >> (@bits_left - 1)) & 1
      @bits_left -= 1
      bit
    end

    def read_bits(count)
      value = 0
      count.times { value = (value << 1) | read_bit }
      value
    end

    private

    def read_entropy_byte
      raise "Truncated JPEG entropy stream." if @position >= @data.bytesize

      byte = @data.getbyte(@position)
      @position += 1
      if byte == 0xFF
        while @position < @data.bytesize && @data.getbyte(@position) == 0xFF
          @position += 1
        end
        raise "Truncated JPEG entropy stream." if @position >= @data.bytesize

        following = @data.getbyte(@position)
        @position += 1
        raise "Unexpected JPEG marker in entropy stream." unless following.zero?

        byte = 0xFF
      end
      byte
    end
  end

  def test_png_round_trip_all_filters_and_invalid_input
    width = 20
    height = 20
    pixels = PngDecodingExample.sample_image(width, height)
    png = PngWriter.write_rgb(width, height, pixels, [0, 1, 2, 3, 4])
    image = PngDecoder.decode(png)
    assert_equal width, image.width
    assert_equal height, image.height
    pixels.each_with_index do |pixel, index|
      assert_equal pixel, image.argb[index] & 0xFFFFFF
      assert_equal 0xFF, (image.argb[index] >> 24) & 0xFF
    end
    assert_operator png.bytesize, :>, 8
    assert_raises(InvalidArgumentError) { PngDecoder.decode("\x01\x02\x03".b) }
    assert_raises(InvalidArgumentError) { PngDecoder.decode(png.byteslice(0, png.bytesize - 20)) }

    summary = PngDecodingExample.run
    assert_equal 16, summary.width
    assert_equal 12, summary.height
    assert_operator summary.png_bytes, :>, 8
    assert summary.pixels_match
  end

  def test_pngsuite_basn2c08_matches_reference_pixels
    png = Support.read_fixture("public/pngsuite/basn2c08.png")
    decoded = PngDecoder.decode(png)
    assert_equal 32, decoded.width
    assert_equal 32, decoded.height
    expected = [
      [0, 0xFFFFFFFF],
      [(32 * 32) - 1, 0xFF000000],
      [(16 * 32) + 16, 0xFFEFFFFF],
      [(1 * 32) + 1, 0xFFFFFFDE],
      [(7 * 32) + 15, 0xFFFFFF10],
      [(24 * 32) + 8, 0xFFF7F7F7]
    ]
    expected.each do |index, argb|
      assert_equal argb, decoded.argb[index]
    end
    sum_r = 0
    sum_g = 0
    sum_b = 0
    decoded.argb.each do |pixel|
      assert_equal 0xFF, (pixel >> 24) & 0xFF
      sum_r += (pixel >> 16) & 0xFF
      sum_g += (pixel >> 8) & 0xFF
      sum_b += pixel & 0xFF
    end
    assert_equal 195_840, sum_r
    assert_equal 195_840, sum_g
    assert_equal 195_840, sum_b

    rgb = decoded.argb.map { |pixel| pixel & 0xFFFFFF }
    encoded = PngWriter.write_rgb(32, 32, rgb, [0, 1, 2, 3, 4])
    redecoded = PngDecoder.decode(encoded)
    assert_equal decoded.argb, redecoded.argb
  end

  def test_jpeg_encoder_produces_decodable_baseline_grayscale
    width = 64
    height = 48
    pixels = JpegEncodingExample.sample_grayscale(width, height)
    jpeg = JpegEncoder.encode(width, height, pixels)
    assert_equal 0xFF, jpeg.getbyte(0)
    assert_equal 0xD8, jpeg.getbyte(1)
    assert_equal 0xFF, jpeg.getbyte(jpeg.bytesize - 2)
    assert_equal 0xD9, jpeg.getbyte(jpeg.bytesize - 1)
    assert_operator jpeg.bytesize, :<, pixels.length
    decoded = decode_jpeg_gray(jpeg)
    assert_equal width, decoded.width
    assert_equal height, decoded.height
    error = 0
    pixels.each_with_index { |pixel, index| error += (pixel - decoded.gray[index]).abs }
    mean_error = error.to_f / pixels.length
    assert_operator mean_error, :<, 12.0, "mean absolute error too high: #{mean_error}"

    summary = JpegEncodingExample.run
    assert_equal width, summary.width
    assert_equal height, summary.height
    assert_equal jpeg.bytesize, summary.jpeg_bytes
    assert_equal pixels.length, summary.raw_bytes
  end

  def test_jpeg_encoder_on_libjpeg_turbo_fixture
    source = Support.read_fixture("public/libjpeg-turbo/testorig.jpg")
    assert_operator source.bytesize, :>, 1000
    assert_equal 0xFF, source.getbyte(0)
    assert_equal 0xD8, source.getbyte(1)
    original = decode_jpeg_gray(source)
    assert_equal 227, original.width
    assert_equal 149, original.height
    gray = original.gray
    jpeg = JpegEncoder.encode(227, 149, gray)
    decoded = decode_jpeg_gray(jpeg)
    assert_equal 227, decoded.width
    assert_equal 149, decoded.height
    error = 0
    gray.each_with_index { |value, index| error += (value - decoded.gray[index]).abs }
    mean_error = error.to_f / gray.length
    assert_operator mean_error, :<, 12.0, "existing-image JPEG error too high: #{mean_error}"
    assert_operator jpeg.bytesize, :<, gray.length
  end

  def test_jpeg2000_wavelet_round_trip_and_public_image
    width = 64
    height = 48
    pixels = JpegEncodingExample.sample_grayscale(width, height)
    encoded = Jpeg2000Encoder.encode(width, height, pixels, 3, 6.0)
    decoded = Jpeg2000Encoder.decode(encoded)
    assert_equal pixels.length, decoded.length
    psnr = Jpeg2000Example.psnr(pixels, decoded)
    assert_operator psnr, :>, 25.0, "JPEG 2000 example PSNR too low: #{psnr}"
    assert_operator encoded.bytesize, :<, pixels.length
    assert_raises(InvalidArgumentError) { Jpeg2000Encoder.encode(width, height, pixels, 5, 6.0) }
    assert_raises(InvalidArgumentError) { Jpeg2000Encoder.decode("bad".b) }
    assert_raises(InvalidArgumentError) { Jpeg2000Encoder.decode(encoded.byteslice(0, 12)) }

    summary = Jpeg2000Example.run
    assert_equal width, summary.width
    assert_equal height, summary.height
    assert_operator summary.psnr, :>, 25.0
    assert_operator summary.encoded_bytes, :<, summary.raw_bytes

    j2k = Support.read_fixture("public/openjpeg/gray.j2k")
    assert_operator j2k.bytesize, :>, 20
    assert_equal 0xFF, j2k.getbyte(0)
    assert_equal 0x4F, j2k.getbyte(1)
    codec = RangeCodec.new
    assert_equal j2k, round_trip_with_codec(codec, j2k)
  end

  def test_lvq_image_round_trip_and_psnr
    width = 64
    height = 48
    pixels = LvqImageExample.sample_image(width, height)
    encoded = LvqImageExample.encode(width, height, pixels, 4, 32, 4)
    decoded = LvqImageExample.decode(encoded)
    assert_equal pixels.length, decoded.length
    psnr = LvqImageExample.psnr(pixels, decoded)
    assert_operator psnr, :>, 20.0, "PSNR too low: #{psnr}"
    assert_operator encoded.bytesize, :<, pixels.length / 2

    summary = LvqImageExample.run
    assert_equal width, summary.width
    assert_equal height, summary.height
    assert_operator summary.psnr, :>, 20.0
    assert_equal encoded.bytesize, summary.encoded_bytes

    assert_raises(InvalidArgumentError) { LvqImageExample.encode(65, 48, pixels, 4, 32, 4) }
    assert_raises(InvalidArgumentError) { LvqImageExample.encode(width, height, pixels, 4, 0, 4) }
    assert_raises(InvalidArgumentError) { LvqImageExample.decode("bad".b) }
    assert_raises(InvalidArgumentError) { LvqImageExample.decode(encoded.byteslice(0, 4)) }
  end

  private

  def round_trip_with_codec(codec, payload, hint = payload.bytesize)
    output = ByteArrayBitOutputStream.new
    codec.encode_to(output, ByteArrayBitInputStream.new(payload), hint)
    encoded = output.to_bytes
    decoded_output = ByteArrayBitOutputStream.new
    codec.decode_from(ByteArrayBitInputStream.new(encoded), decoded_output, hint)
    decoded_output.to_bytes
  end

  def decode_jpeg_gray(data)
    width, height, rgb = decode_jpeg_rgb(data)
    gray = rgb.map { |red, green, blue| ((299 * red) + (587 * green) + (114 * blue) + 500) / 1000 }
    DecodedJpeg.new(width: width, height: height, gray: gray)
  end

  def decode_jpeg_rgb(data)
    raise "Invalid JPEG signature." unless data.is_a?(String) && data.bytesize >= 2 &&
                                             data.getbyte(0) == 0xFF && data.getbyte(1) == 0xD8

    quant_tables = Array.new(4) { Array.new(64, 0) }
    dc_tables = Array.new(4)
    ac_tables = Array.new(4)
    components = []
    scan_components = []
    width = 0
    height = 0
    entropy_start = 0
    position = 2
    while position + 1 < data.bytesize
      if data.getbyte(position) != 0xFF
        position += 1
        next
      end
      marker_pos = position + 1
      while marker_pos < data.bytesize && data.getbyte(marker_pos) == 0xFF
        marker_pos += 1
      end
      break if marker_pos >= data.bytesize

      marker = data.getbyte(marker_pos)
      position = marker_pos + 1
      break if marker == 0xD9
      next if marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)
      break if position + 2 > data.bytesize

      length = be_u16(data, position)
      payload_start = position + 2
      payload_end = position + length
      raise "Truncated JPEG segment." if payload_end > data.bytesize

      payload = data.byteslice(payload_start, payload_end - payload_start)
      case marker
      when 0xDB
        parse_quant_tables(payload, quant_tables)
      when 0xC4
        parse_huffman_tables(payload, dc_tables, ac_tables)
      when 0xC0
        height, width, components = parse_sof0(payload)
      when 0xDA
        scan_components = parse_sos(payload, components)
        entropy_start = payload_end
        break
      end
      position = payload_end
    end

    zigzag = DCP::ZigZagUtil.zigzag_order(8)
    max_h = components.map(&:h).max
    max_v = components.map(&:v).max
    mcu_x_count = (width + (max_h * 8) - 1) / (max_h * 8)
    mcu_y_count = (height + (max_v * 8) - 1) / (max_v * 8)
    plane_widths = []
    plane_heights = []
    planes = []
    components.each do |component|
      plane_width = mcu_x_count * component.h * 8
      plane_height = mcu_y_count * component.v * 8
      plane_widths << plane_width
      plane_heights << plane_height
      planes << Array.new(plane_width * plane_height, 0)
    end

    predictors = Array.new(components.length, 0)
    reader = EntropyReader.new(data, entropy_start)
    mcu_y_count.times do |mcu_y|
      mcu_x_count.times do |mcu_x|
        scan_components.each do |scan|
          component = components[scan.comp_index]
          dc_table = dc_tables[scan.dc_id]
          ac_table = ac_tables[scan.ac_id]
          raise "Missing JPEG Huffman table." if dc_table.nil? || ac_table.nil?

          quant = quant_tables[component.quant_id]
          component.v.times do |v|
            component.h.times do |h|
              block, predictor = decode_jpeg_block(reader, dc_table, ac_table, quant, zigzag,
                                                   predictors[scan.comp_index])
              predictors[scan.comp_index] = predictor
              block_x = ((mcu_x * component.h) + h) * 8
              block_y = ((mcu_y * component.v) + v) * 8
              plane_width = plane_widths[scan.comp_index]
              plane = planes[scan.comp_index]
              8.times do |row|
                8.times do |column|
                  plane[((block_y + row) * plane_width) + block_x + column] = block[(row * 8) + column]
                end
              end
            end
          end
        end
      end
    end

    rgb = Array.new(width * height)
    height.times do |y|
      width.times do |x|
        if components.length == 1
          value = sample_plane(planes[0], plane_widths[0], plane_heights[0], x, y, 1, 1, max_h, max_v)
          rgb[(y * width) + x] = [value, value, value]
        else
          luma = sample_plane(planes[0], plane_widths[0], plane_heights[0], x, y,
                              components[0].h, components[0].v, max_h, max_v).to_f
          cb = sample_plane(planes[1], plane_widths[1], plane_heights[1], x, y,
                            components[1].h, components[1].v, max_h, max_v).to_f - 128.0
          cr = sample_plane(planes[2], plane_widths[2], plane_heights[2], x, y,
                            components[2].h, components[2].v, max_h, max_v).to_f - 128.0
          rgb[(y * width) + x] = [
            clamp_jpeg_sample(luma + (1.402 * cr)),
            clamp_jpeg_sample(luma - (0.344136 * cb) - (0.714136 * cr)),
            clamp_jpeg_sample(luma + (1.772 * cb))
          ]
        end
      end
    end
    [width, height, rgb]
  end

  def parse_quant_tables(payload, quant_tables)
    index = 0
    while index < payload.bytesize
      info = payload.getbyte(index)
      index += 1
      precision = info >> 4
      table_id = info & 0x0F
      table = quant_tables[table_id]
      64.times do |slot|
        if precision.zero?
          table[slot] = payload.getbyte(index)
          index += 1
        else
          table[slot] = be_u16(payload, index)
          index += 2
        end
      end
    end
  end

  def parse_huffman_tables(payload, dc_tables, ac_tables)
    index = 0
    while index < payload.bytesize
      info = payload.getbyte(index)
      index += 1
      table_class = info >> 4
      table_id = info & 0x0F
      counts = payload.byteslice(index, 16).bytes
      index += 16
      total = counts.sum
      values = payload.byteslice(index, total).bytes
      index += total
      table = HuffmanTable.new(counts, values)
      if table_class.zero?
        dc_tables[table_id] = table
      else
        ac_tables[table_id] = table
      end
    end
  end

  def parse_sof0(payload)
    raise "Unsupported JPEG precision." unless payload.getbyte(0) == 8

    height = be_u16(payload, 1)
    width = be_u16(payload, 3)
    component_count = payload.getbyte(5)
    components = Array.new(component_count) do |component_number|
      offset = 6 + (component_number * 3)
      sampling = payload.getbyte(offset + 1)
      JpegComponent.new(
        identifier: payload.getbyte(offset),
        h: sampling >> 4,
        v: sampling & 0x0F,
        quant_id: payload.getbyte(offset + 2)
      )
    end
    [height, width, components]
  end

  def parse_sos(payload, components)
    scan_count = payload.getbyte(0)
    Array.new(scan_count) do |scan_number|
      offset = 1 + (scan_number * 2)
      component_id = payload.getbyte(offset)
      tables = payload.getbyte(offset + 1)
      comp_index = components.index { |component| component.identifier == component_id }
      raise "Unknown JPEG component." if comp_index.nil?

      ScanComponent.new(comp_index: comp_index, dc_id: tables >> 4, ac_id: tables & 0x0F)
    end
  end

  def decode_jpeg_block(reader, dc_table, ac_table, quant, zigzag, predictor)
    coefficients = Array.new(64, 0.0)
    dc_symbol = dc_table.decode(reader)
    dc_difference = dc_symbol.zero? ? 0 : extend_jpeg_amplitude(reader.read_bits(dc_symbol), dc_symbol)
    predictor += dc_difference
    coefficients[0] = (predictor * quant[0]).to_f
    k = 1
    while k < 64
      symbol = ac_table.decode(reader)
      run = symbol >> 4
      size = symbol & 0x0F
      if size.zero?
        if run == 15
          k += 16
          next
        end
        break
      end
      k += run
      break if k >= 64

      value = extend_jpeg_amplitude(reader.read_bits(size), size)
      coefficients[zigzag[k]] = (value * quant[k]).to_f
      k += 1
    end
    spatial = DCP::DiscreteCosineTransform.inverse_2d(coefficients, 8)
    block = Array.new(64) { |index| clamp_jpeg_sample(spatial[index] + 128.0) }
    [block, predictor]
  end

  def extend_jpeg_amplitude(bits, size)
    return bits if size <= 0 || bits >= (1 << (size - 1))

    bits - ((1 << size) - 1)
  end

  def sample_plane(plane, plane_width, plane_height, x, y, h, v, max_h, max_v)
    sx = [plane_width - 1, (x * h) / max_h].min
    sy = [plane_height - 1, (y * v) / max_v].min
    plane[(sy * plane_width) + sx]
  end

  def clamp_jpeg_sample(value)
    rounded = (value + 0.5).floor
    return 0 if rounded.negative?
    return 255 if rounded > 255

    rounded
  end

  def be_u16(data, offset)
    (data.getbyte(offset) << 8) | data.getbyte(offset + 1)
  end
end
