# frozen_string_literal: true

require "dcp"
require_relative "video_support"

module DCP
  module Examples
    class VvcFrameCodec
      MAGIC = "DCPVVC\x01".b.freeze
      MINIMUM_BLOCK = 4
      MAXIMUM_BLOCK = 16
      LOOP_FILTER_THRESHOLD = 8
      SPLIT_VARIANCE = 120.0
      PREDICTION_FALLBACK = 128

      class << self
        def encode(width, height, pixels, quantization_step)
          validate_encode_arguments(width, height, pixels, quantization_step)
          step = quantization_step.to_f
          padded_width = pad(width)
          padded_height = pad(height)
          original = pad_frame(width, height, pixels, padded_width, padded_height)
          reconstructed = Array.new(padded_width * padded_height, PREDICTION_FALLBACK)

          should_split = lambda do |block|
            block_variance(original, padded_width, block) > SPLIT_VARIANCE
          end
          blocks = Quadtree.partition(
            padded_width, padded_height, MINIMUM_BLOCK, MAXIMUM_BLOCK, should_split
          )

          varints = String.new(encoding: Encoding::BINARY)
          VideoSupport.write_varint(varints, blocks.length)
          blocks.each do |block|
            best_mode = 0
            best_sad = nil
            IntraPredictor::MODE_COUNT.times do |mode|
              prediction = IntraPredictor.predict(
                reconstructed, padded_width, padded_height,
                block.x, block.y, block.size, mode, PREDICTION_FALLBACK
              )
              sad = block_sad(original, padded_width, block, prediction)
              if best_sad.nil? || sad < best_sad
                best_sad = sad
                best_mode = mode
              end
            end

            prediction = IntraPredictor.predict(
              reconstructed, padded_width, padded_height,
              block.x, block.y, block.size, best_mode, PREDICTION_FALLBACK
            )
            residual = block_residual(original, padded_width, block, prediction)
            transformed = DiscreteCosineTransform.forward_2d(residual, block.size)
            quantized = ScalarQuantizer.quantize(transformed, step)

            VideoSupport.write_varint(varints, block.x)
            VideoSupport.write_varint(varints, block.y)
            VideoSupport.write_varint(varints, block.size)
            VideoSupport.write_varint(varints, best_mode)
            quantized.each { |coefficient| VideoSupport.write_varint(varints, coefficient) }

            reconstruct_block(
              reconstructed, padded_width, padded_height, block, best_mode, quantized, step
            )
          end

          varint_data = varints.b
          compressed = VideoSupport.encode_stream(RangeCodec.new, varint_data)
          output = ByteArrayBitOutputStream.new
          output.write_bytes(MAGIC)
          UnsignedInteger.new(width, 16).write_to(output)
          UnsignedInteger.new(height, 16).write_to(output)
          Decimal.new(step).write_to(output)
          UnsignedInteger.new(varint_data.bytesize, 32).write_to(output)
          UnsignedInteger.new(compressed.bytesize, 32).write_to(output)
          output.write_bytes(compressed)
          output.to_bytes
        end

        def decode(encoded)
          if encoded.nil? || !encoded.is_a?(String) || encoded.bytesize < MAGIC.bytesize
            raise InvalidArgumentError, "Invalid VVC example stream."
          end

          input = ByteArrayBitInputStream.new(encoded)
          begin
            magic = input.read_bytes(MAGIC.bytesize)
            raise InvalidArgumentError, "Invalid VVC example stream." unless magic == MAGIC

            width = UnsignedInteger.read_from(input, 16).value
            height = UnsignedInteger.read_from(input, 16).value
            quantization_step = Decimal.read_from(input).double_value
            varint_length = read_length(input)
            compressed_length = read_length(input)
            raise InvalidArgumentError, "Invalid VVC example dimensions." unless width.positive? && height.positive?
            if compressed_length > input.available
              raise InvalidArgumentError, "Invalid VVC example dimensions."
            end

            compressed = input.read_bytes(compressed_length)
            varint_data = VideoSupport.decode_stream(RangeCodec.new, compressed, varint_length)
            padded_width = pad(width)
            padded_height = pad(height)
            reconstructed = Array.new(padded_width * padded_height, PREDICTION_FALLBACK)
            position = 0
            block_count, position = VideoSupport.read_varint(varint_data, position)
            if block_count.negative?
              raise InvalidArgumentError, "Invalid VVC example block count."
            end

            block_count.times do
              x, position = VideoSupport.read_varint(varint_data, position)
              y, position = VideoSupport.read_varint(varint_data, position)
              size, position = VideoSupport.read_varint(varint_data, position)
              mode, position = VideoSupport.read_varint(varint_data, position)
              unless size.positive? && size <= MAXIMUM_BLOCK && (size & (size - 1)).zero?
                raise InvalidArgumentError, "Invalid VVC example block size."
              end

              quantized = Array.new(size * size)
              quantized.length.times do |coefficient|
                quantized[coefficient], position = VideoSupport.read_varint(varint_data, position)
              end
              reconstruct_block(
                reconstructed, padded_width, padded_height,
                Quadtree::Block.new(x, y, size), mode, quantized, quantization_step
              )
            end

            LoopFilter.deblock(
              reconstructed, padded_width, padded_height,
              MINIMUM_BLOCK, LOOP_FILTER_THRESHOLD
            )
            pixels = []
            height.times do |y|
              source = y * padded_width
              pixels.concat(reconstructed[source, width])
            end
            pixels
          rescue InvalidStateError
            raise InvalidArgumentError, "Invalid VVC example stream."
          end
        end

        private

        def validate_encode_arguments(width, height, pixels, quantization_step)
          unless width.is_a?(Integer) && height.is_a?(Integer) &&
                 width.positive? && height.positive? && width <= 0xFFFF && height <= 0xFFFF
            raise InvalidArgumentError, "Invalid VVC example image dimensions."
          end
          unless pixels.is_a?(Array) && pixels.length == width * height
            raise InvalidArgumentError, "Invalid VVC example image dimensions."
          end
          unless pixels.all? { |pixel| pixel.is_a?(Integer) }
            raise InvalidArgumentError, "Invalid VVC example pixel values."
          end
          unless quantization_step.is_a?(Numeric) &&
                 quantization_step.to_f.positive? && quantization_step.to_f.finite?
            raise InvalidArgumentError, "Quantization step must be positive and finite."
          end
        end

        def pad(size)
          ((size + MAXIMUM_BLOCK - 1) / MAXIMUM_BLOCK) * MAXIMUM_BLOCK
        end

        def pad_frame(width, height, pixels, padded_width, padded_height)
          result = Array.new(padded_width * padded_height)
          padded_height.times do |y|
            source_y = [height - 1, y].min
            padded_width.times do |x|
              source_x = [width - 1, x].min
              result[(y * padded_width) + x] = pixels[(source_y * width) + source_x]
            end
          end
          result
        end

        def block_variance(frame, width, block)
          total = 0.0
          sum_squares = 0.0
          count = (block.size * block.size).to_f
          block.size.times do |row|
            block.size.times do |column|
              value = frame[((block.y + row) * width) + block.x + column].to_f
              total += value
              sum_squares += value * value
            end
          end
          mean = total / count
          (sum_squares / count) - (mean * mean)
        end

        def block_sad(original, width, block, prediction)
          sad = 0
          block.size.times do |row|
            block.size.times do |column|
              target = original[((block.y + row) * width) + block.x + column]
              sad += (target - prediction[(row * block.size) + column]).abs
            end
          end
          sad
        end

        def block_residual(original, width, block, prediction)
          residual = Array.new(block.size * block.size, 0.0)
          block.size.times do |row|
            block.size.times do |column|
              index = (row * block.size) + column
              target = original[((block.y + row) * width) + block.x + column]
              residual[index] = (target - prediction[index]).to_f
            end
          end
          residual
        end

        def reconstruct_block(reconstructed, width, height, block, mode, quantized, quantization_step)
          prediction = IntraPredictor.predict(
            reconstructed, width, height,
            block.x, block.y, block.size, mode, PREDICTION_FALLBACK
          )
          coefficients = ScalarQuantizer.dequantize(quantized, quantization_step)
          residual = DiscreteCosineTransform.inverse_2d(coefficients, block.size)
          block.size.times do |row|
            block.size.times do |column|
              index = (row * block.size) + column
              value = (prediction[index] + residual[index] + 0.5).floor
              reconstructed[((block.y + row) * width) + block.x + column] =
                [[0, value].max, 255].min
            end
          end
          nil
        end

        def read_length(input)
          value = UnsignedInteger.read_from(input, 32).value
          raise InvalidArgumentError, "Invalid VVC example dimensions." if value > 0x7FFFFFFF

          value
        end
      end
    end
  end
end
