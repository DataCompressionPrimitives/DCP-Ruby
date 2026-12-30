# frozen_string_literal: true

require "dcp"
require_relative "support"
require_relative "jpeg2000_encoder"
require_relative "jpeg_encoding_example"

module DCP
  module Examples
    Jpeg2000Summary = Struct.new(:width, :height, :encoded_bytes, :raw_bytes, :psnr, keyword_init: true)

    class Jpeg2000Example
      def self.psnr(original, reconstructed)
        validate_images(original, reconstructed)
        return Float::NAN if original.empty?

        error = 0.0
        original.each_with_index do |value, index|
          difference = (value - reconstructed[index]).to_f
          error += difference * difference
        end
        mean_squared_error = error / original.length
        return Float::INFINITY if mean_squared_error.zero?

        10.0 * Math.log10((255.0 * 255.0) / mean_squared_error)
      end

      def self.run
        width = 64
        height = 48
        pixels = JpegEncodingExample.sample_grayscale(width, height)
        encoded = Jpeg2000Encoder.encode(width, height, pixels, 3, 6.0)
        decoded = Jpeg2000Encoder.decode(encoded)
        Jpeg2000Summary.new(
          width: width,
          height: height,
          encoded_bytes: encoded.bytesize,
          raw_bytes: pixels.length,
          psnr: psnr(pixels, decoded)
        )
      end

      def self.validate_images(original, reconstructed)
        raise InvalidArgumentError, "Image arrays must not be null." if original.nil? || reconstructed.nil?
        unless original.respond_to?(:length) && reconstructed.respond_to?(:length) &&
               original.length == reconstructed.length
          raise InvalidArgumentError, "Image sizes must match."
        end
      end
      private_class_method :validate_images
    end
  end
end
