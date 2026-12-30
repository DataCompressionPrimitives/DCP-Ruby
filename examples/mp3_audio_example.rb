# frozen_string_literal: true

require "dcp"
require_relative "example_metrics"
require_relative "example_streams"

module DCP
  module Examples
    module Mp3AudioExample
      FRAME_SIZE = 576
      MAGIC = "DCPMP3\x01".b.freeze
      INT32_MAX = (1 << 31) - 1
      SHORT_MIN = -32_768
      SHORT_MAX = 32_767

      Mp3AudioSummary = Struct.new(
        :samples, :encoded_bytes, :raw_pcm_bytes, :snr,
        keyword_init: true
      )

      module_function

      def sample_audio(sample_rate, sample_count)
        fundamental = WaveGenerator.generate_sine(sample_count, 220.0, sample_rate.to_f, 0.55)
        second_harmonic = WaveGenerator.generate_sine(sample_count, 440.0, sample_rate.to_f, 0.25)
        third_harmonic = WaveGenerator.generate_sine(sample_count, 880.0, sample_rate.to_f, 0.12)
        Array.new(sample_count) do |index|
          envelope = 0.25 + 0.75 * Math.exp(-3.0 * index / sample_rate)
          value = envelope * (fundamental[index] + second_harmonic[index] + third_harmonic[index])
          clamp_int16(java_round(value * 22_000.0))
        end
      end

      def encode(samples)
        raise InvalidArgumentError, "Samples must not be null." if samples.nil?

        frame_count = (samples.length + FRAME_SIZE - 1) / FRAME_SIZE
        output = ByteArrayBitOutputStream.new
        output.write_bytes(MAGIC)
        UnsignedInteger.new(samples.length, 32).write_to(output)
        range_codec = RangeCodec.new
        frame_count.times do |frame|
          samples_in_frame = Array.new(FRAME_SIZE, 0.0)
          FRAME_SIZE.times do |offset|
            sample_index = (frame * FRAME_SIZE) + offset
            samples_in_frame[offset] = samples[sample_index].to_f if sample_index < samples.length
          end
          normalized = DiscreteCosineTransform.forward(samples_in_frame)
          peak = normalized.map(&:abs).max
          step = peak.positive? ? peak / 127.0 : 1.0
          quantized_values = ScalarQuantizer.quantize_values(normalized, step)
          quantized = String.new(capacity: FRAME_SIZE, encoding: Encoding::BINARY)
          quantized_values.each do |value|
            if value < -128 || value > 127
              raise InvalidStateError, "Adaptive MP3 example quantization overflow."
            end

            quantized << (value & 0xFF)
          end
          compressed = ExampleStreams.encode(range_codec, quantized)
          UnsignedInteger.new(float32_bits(step), 32).write_to(output)
          UnsignedInteger.new(compressed.bytesize, 32).write_to(output)
          output.write_bytes(compressed)
        end
        output.to_bytes
      end

      def decode(encoded)
        raise InvalidArgumentError, "Encoded data must not be null." if encoded.nil?
        if encoded.bytesize < MAGIC.bytesize + 4
          raise InvalidArgumentError, "Invalid MP3 example frame stream."
        end

        input_stream = ByteArrayBitInputStream.new(encoded)
        magic = input_stream.read_bytes(MAGIC.bytesize)
        raise InvalidArgumentError, "Invalid MP3 example frame stream." unless magic == MAGIC

        sample_count = UnsignedInteger.read_from(input_stream, 32).value
        if sample_count > INT32_MAX
          raise InvalidArgumentError, "MP3 sample count is out of range."
        end

        output = Array.new(sample_count, 0)
        output_position = 0
        range_codec = RangeCodec.new
        while output_position < sample_count
          step_bits = UnsignedInteger.read_from(input_stream, 32).value
          step = float32_from_bits(step_bits)
          payload_length = UnsignedInteger.read_from(input_stream, 32).value
          if payload_length > INT32_MAX
            raise InvalidArgumentError, "MP3 payload length is out of range."
          end

          compressed = input_stream.read_bytes(payload_length)
          quantized = ExampleStreams.decode(range_codec, compressed, FRAME_SIZE)
          spectrum = ScalarQuantizer.dequantize_bytes(quantized, step)
          samples = DiscreteCosineTransform.inverse(spectrum)
          samples.each do |sample|
            break if output_position >= sample_count

            output[output_position] = clamp_int16(java_round(sample))
            output_position += 1
          end
        end
        output
      end

      def snr(original, reconstructed)
        ExampleMetrics.snr(original, reconstructed)
      end

      def read_mono_wav(wav)
        if wav.nil? || !wav.is_a?(String) || wav.bytesize < 12 || wav.byteslice(0, 4) != "RIFF"
          raise InvalidArgumentError, "Invalid WAV header."
        end

        raw = wav.b
        position = 12
        channels = 1
        bits_per_sample = 16
        data_start = -1
        data_length = 0
        while position + 8 <= raw.bytesize
          chunk_id = raw.byteslice(position, 4)
          size = raw.byteslice(position + 4, 4).unpack1("V")
          body = position + 8
          if chunk_id == "fmt "
            if body + 16 > raw.bytesize
              raise InvalidArgumentError, "Unsupported WAV format."
            end

            channels = raw.byteslice(body + 2, 2).unpack1("v")
            bits_per_sample = raw.byteslice(body + 14, 2).unpack1("v")
          elsif chunk_id == "data"
            data_start = body
            data_length = [size, raw.bytesize - body].min
            break
          end
          position = body + size + (size & 1)
        end
        if data_start.negative? || ![8, 16].include?(bits_per_sample) || channels <= 0
          raise InvalidArgumentError, "Unsupported WAV format."
        end

        bytes_per_sample = bits_per_sample / 8
        frame_bytes = bytes_per_sample * channels
        sample_count = data_length / frame_bytes
        Array.new(sample_count) do |index|
          mixed = 0
          channels.times do |channel|
            offset = data_start + (index * frame_bytes) + (channel * bytes_per_sample)
            mixed +=
              if bits_per_sample == 16
                raw.byteslice(offset, 2).unpack1("s<")
              else
                raw.getbyte(offset) - 128
              end
          end
          clamp_int16(truncating_division(mixed, channels))
        end
      end

      def run
        original = sample_audio(8000, FRAME_SIZE * 4)
        encoded = encode(original)
        decoded = decode(encoded)
        Mp3AudioSummary.new(
          samples: original.length,
          encoded_bytes: encoded.bytesize,
          raw_pcm_bytes: original.length * 2,
          snr: snr(original, decoded)
        )
      end

      def java_round(value)
        (value + 0.5).floor
      end
      private_class_method :java_round

      def clamp_int16(value)
        value.clamp(SHORT_MIN, SHORT_MAX)
      end
      private_class_method :clamp_int16

      def float32_bits(value)
        [value.to_f].pack("g").unpack1("N")
      end
      private_class_method :float32_bits

      def float32_from_bits(bits)
        [bits & 0xFFFFFFFF].pack("N").unpack1("g")
      end
      private_class_method :float32_from_bits

      def truncating_division(value, divisor)
        value.negative? ? -((-value) / divisor) : value / divisor
      end
      private_class_method :truncating_division
    end

    Mp3AudioSummary = Mp3AudioExample::Mp3AudioSummary
  end
end
