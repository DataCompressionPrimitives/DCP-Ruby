# frozen_string_literal: true

require "dcp"
require_relative "video_support"

module DCP
  module Examples
    Mp4BpFrameSummary = Struct.new(
      :frame_count, :raw_bytes, :encoded_bytes, :exact,
      keyword_init: true
    )

    class Mp4BpFrameExample
      Summary = Mp4BpFrameSummary
      WIDTH = 32
      HEIGHT = 32
      FRAME_SIZE = WIDTH * HEIGHT
      TYPE_I = 0
      TYPE_P = 1
      TYPE_B = 2
      MAGIC = "DCPMP4BP\x01".b.freeze
      NONE = 0xFFFFFFFF
      SEARCH_RADIUS = 4
      GOP_SIZE = 4

      class << self
        def sample_frame(frame_index)
          unless frame_index.is_a?(Integer)
            raise InvalidArgumentError, "Frame index must be an integer."
          end

          frame = Array.new(FRAME_SIZE)
          shift_x = frame_index * 3
          shift_y = frame_index * 2
          HEIGHT.times do |y|
            WIDTH.times do |x|
              sx = x + shift_x
              sy = y + shift_y
              checker = (VideoSupport.trunc_div(sx, 8) + VideoSupport.trunc_div(sy, 8)) & 1
              value =
                if checker.zero?
                  40 + VideoSupport.trunc_mod((sx * 3) + (sy * 2), 120)
                else
                  180 + VideoSupport.trunc_mod(sx + sy, 50)
                end
              frame[(y * WIDTH) + x] = value & 0xFF
            end
          end
          frame.pack("C*")
        end

        def encode(frames)
          raise InvalidArgumentError, "Frames must not be null." if frames.nil?
          unless frames.is_a?(Array)
            raise InvalidArgumentError, "Frames must be an Array."
          end
          unless (frames.length % GOP_SIZE).zero?
            raise InvalidArgumentError, "Expected whole four-frame GOPs (I, B, B, P)."
          end
          frames.each do |frame|
            if !frame.is_a?(String) || frame.bytesize != FRAME_SIZE
              raise InvalidArgumentError, "Invalid frame dimensions."
            end
          end

          output = ByteArrayBitOutputStream.new
          output.write_bytes(MAGIC)
          UnsignedInteger.new(WIDTH, 16).write_to(output)
          UnsignedInteger.new(HEIGHT, 16).write_to(output)
          UnsignedInteger.new(frames.length, 16).write_to(output)
          encoded_frame_count = 0
          start = 0
          while start < frames.length
            encode_i(frames[start], start, output)
            encode_p(frames[start + 3], frames[start], start, start + 3, output)
            encode_b(
              frames[start + 1], frames[start], frames[start + 3],
              start, start + 3, start + 1, output
            )
            encode_b(
              frames[start + 2], frames[start], frames[start + 3],
              start, start + 3, start + 2, output
            )
            encoded_frame_count += GOP_SIZE
            start += GOP_SIZE
          end
          raise InvalidStateError, "Frame count mismatch." unless encoded_frame_count == frames.length

          output.to_bytes
        end

        def decode(encoded)
          if encoded.nil? || !encoded.is_a?(String) || encoded.bytesize < MAGIC.bytesize
            raise InvalidArgumentError, "Invalid MP4 BP example stream."
          end

          input = ByteArrayBitInputStream.new(encoded)
          begin
            magic = input.read_bytes(MAGIC.bytesize)
            raise InvalidArgumentError, "Invalid MP4 BP example stream." unless magic == MAGIC

            width = UnsignedInteger.read_from(input, 16).value
            height = UnsignedInteger.read_from(input, 16).value
            frame_count = UnsignedInteger.read_from(input, 16).value
            unless width == WIDTH && height == HEIGHT
              raise InvalidArgumentError, "Unexpected frame dimensions."
            end

            decoded = Array.new(frame_count)
            decoded_frames = 0
            while decoded_frames < frame_count
              display_index = UnsignedInteger.read_from(input, 32).value
              frame_type = UnsignedInteger.read_from(input, 8).value
              dx = UnsignedInteger.read_from(input, 8).value - 128
              dy = UnsignedInteger.read_from(input, 8).value - 128
              selector = UnsignedInteger.read_from(input, 8).value
              reference_a = UnsignedInteger.read_from(input, 32).value
              reference_b = UnsignedInteger.read_from(input, 32).value
              payload_length = UnsignedInteger.read_from(input, 32).value
              if payload_length > 0x7FFFFFFF || payload_length > input.available
                raise InvalidArgumentError, "Invalid payload length."
              end

              payload = input.read_bytes(payload_length)
              frame = decode_frame(
                frame_type, selector, dx, dy, reference_a, reference_b,
                payload, decoded, frame_count
              )
              if display_index >= frame_count
                raise InvalidArgumentError, "Display frame index out of range."
              end
              if !decoded[display_index].nil?
                raise InvalidArgumentError, "Duplicate display frame index."
              end

              decoded[display_index] = frame
              decoded_frames += 1
            end
            if decoded.any?(&:nil?)
              raise InvalidStateError, "Incomplete decoded frame set."
            end

            decoded
          rescue InvalidStateError
            raise InvalidArgumentError, "Invalid MP4 BP example stream."
          end
        end

        def run
          frames = Array.new(8) { |frame| sample_frame(frame) }
          encoded = encode(frames)
          decoded = decode(encoded)
          exact = decoded.length == frames.length &&
                  frames.each_index.all? { |index| frames[index] == decoded[index] }
          Mp4BpFrameSummary.new(
            frame_count: frames.length,
            raw_bytes: frames.length * FRAME_SIZE,
            encoded_bytes: encoded.bytesize,
            exact: exact
          ).freeze
        end

        private

        def encode_i(frame, display_index, output)
          payload = VideoSupport.encode_stream(LzCodec.new, frame)
          write_header(output, display_index, TYPE_I, 0, 0, 0, NONE, NONE, payload.bytesize)
          output.write_bytes(payload)
        end

        def encode_p(current, reference, reference_display_index, display_index, output)
          dx, dy = MotionPredictor.find_best_translation(
            reference, current, WIDTH, HEIGHT, SEARCH_RADIUS
          )
          residual = MotionPredictor.residual(reference, current, WIDTH, HEIGHT, dx, dy)
          payload = VideoSupport.encode_stream(RangeCodec.new, residual)
          write_header(
            output, display_index, TYPE_P, dx, dy, 0,
            reference_display_index, NONE, payload.bytesize
          )
          output.write_bytes(payload)
        end

        def encode_b(current, past_reference, future_reference, past_index, future_index,
                     display_index, output)
          past_dx, past_dy = MotionPredictor.find_best_translation(
            past_reference, current, WIDTH, HEIGHT, SEARCH_RADIUS
          )
          future_dx, future_dy = MotionPredictor.find_best_translation(
            future_reference, current, WIDTH, HEIGHT, SEARCH_RADIUS
          )
          past_residual = MotionPredictor.residual(
            past_reference, current, WIDTH, HEIGHT, past_dx, past_dy
          )
          future_residual = MotionPredictor.residual(
            future_reference, current, WIDTH, HEIGHT, future_dx, future_dy
          )
          use_past = absolute_sum(past_residual) <= absolute_sum(future_residual)
          dx, dy = use_past ? [past_dx, past_dy] : [future_dx, future_dy]
          residual = use_past ? past_residual : future_residual
          payload = VideoSupport.encode_stream(RangeCodec.new, residual)
          write_header(
            output, display_index, TYPE_B, dx, dy, use_past ? 0 : 1,
            past_index, future_index, payload.bytesize
          )
          output.write_bytes(payload)
        end

        def write_header(output, display_index, frame_type, dx, dy, reference_selector,
                         reference_a, reference_b, payload_length)
          UnsignedInteger.new(display_index, 32).write_to(output)
          UnsignedInteger.new(frame_type, 8).write_to(output)
          UnsignedInteger.new((dx + 128) & 0xFF, 8).write_to(output)
          UnsignedInteger.new((dy + 128) & 0xFF, 8).write_to(output)
          UnsignedInteger.new(reference_selector & 0xFF, 8).write_to(output)
          UnsignedInteger.new(reference_a & 0xFFFFFFFF, 32).write_to(output)
          UnsignedInteger.new(reference_b & 0xFFFFFFFF, 32).write_to(output)
          UnsignedInteger.new(payload_length, 32).write_to(output)
        end

        def decode_frame(frame_type, selector, dx, dy, reference_a, reference_b,
                         payload, decoded, frame_count)
          if frame_type == TYPE_I
            return VideoSupport.decode_stream(LzCodec.new, payload, FRAME_SIZE)
          end
          unless frame_type == TYPE_P || frame_type == TYPE_B
            raise InvalidArgumentError, "Unknown frame type."
          end

          reference_index =
            if frame_type == TYPE_P
              reference_a
            elsif selector.zero?
              reference_a
            else
              reference_b
            end
          if reference_index >= frame_count
            raise InvalidArgumentError, "Reference frame index out of range."
          end
          reference = decoded[reference_index]
          raise InvalidArgumentError, "Reference frame has not been decoded yet." if reference.nil?

          residual = VideoSupport.decode_stream(RangeCodec.new, payload, FRAME_SIZE)
          MotionPredictor.reconstruct(reference, residual, WIDTH, HEIGHT, dx, dy)
        end

        def absolute_sum(values)
          total = 0
          values.each_byte do |value|
            signed = value >= 128 ? value - 256 : value
            total += signed.abs
          end
          total
        end
      end
    end
  end
end
