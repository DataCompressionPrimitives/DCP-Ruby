# frozen_string_literal: true

module DCP
  # Sinusoidal vocoder frame analysis, synthesis and compact parameter framing.
  module SinusoidalVocoder
    MAXIMUM_SINUSOIDS = 64
    MAXIMUM_SAMPLE_RATE = 1_000_000
    AMPLITUDE_BITS = Constants::BITS_IN_A_SHORT
    FREQUENCY_BITS = Constants::BITS_IN_AN_INT
    PHASE_BITS = Constants::BITS_IN_A_SHORT
    COUNT_BITS = Constants::BITS_IN_A_BYTE
    AMPLITUDE_QUANTIZATION_MAX = ((1 << AMPLITUDE_BITS) - 1).to_f
    PHASE_QUANTIZATION_MAX = ((1 << PHASE_BITS) - 1).to_f
    DECIHERTZ_PER_HERTZ = 10.0
    FULL_TURN = 2.0 * Math::PI
    SHORT_MIN = -32_768
    SHORT_MAX = 32_767

    # A single sinusoidal component.
    class Sinusoid
      attr_reader :amplitude, :frequency_hz, :phase_radians

      def initialize(amplitude, frequency_hz, phase_radians)
        unless amplitude.is_a?(Numeric) && amplitude >= 0.0 && amplitude.to_f.finite?
          raise InvalidArgumentError, "Amplitude must be finite and non-negative."
        end
        unless frequency_hz.is_a?(Numeric) && frequency_hz >= 0.0 && frequency_hz.to_f.finite?
          raise InvalidArgumentError, "Frequency must be finite and non-negative."
        end
        unless phase_radians.is_a?(Numeric) && phase_radians.to_f.finite?
          raise InvalidArgumentError, "Phase must be finite."
        end

        @amplitude = amplitude.to_f
        @frequency_hz = frequency_hz.to_f
        @phase_radians = phase_radians.to_f
        freeze
      end

      def ==(other)
        other.is_a?(Sinusoid) &&
          @amplitude == other.amplitude &&
          @frequency_hz == other.frequency_hz &&
          @phase_radians == other.phase_radians
      end
      alias eql? ==

      def hash
        [@amplitude, @frequency_hz, @phase_radians].hash
      end
    end

    # Immutable vocoder frame with sample metadata and sinusoid parameters.
    class Frame
      attr_reader :sample_rate, :sample_count

      def initialize(sample_rate, sample_count, sinusoids)
        if sample_rate <= 0 || sample_rate > MAXIMUM_SAMPLE_RATE
          raise InvalidArgumentError,
                "Sample rate must be in range 1-#{MAXIMUM_SAMPLE_RATE} Hz."
        end
        raise InvalidArgumentError, "Sample count must be positive." if sample_count <= 0
        if sinusoids.nil? || sinusoids.length > MAXIMUM_SINUSOIDS
          raise InvalidArgumentError,
                "Sinusoid list must not be null or exceed #{MAXIMUM_SINUSOIDS} entries."
        end
        sinusoids.each do |sinusoid|
          raise InvalidArgumentError, "Sinusoid entries must not be null." if sinusoid.nil?
        end

        @sample_rate = sample_rate
        @sample_count = sample_count
        @sinusoids = sinusoids.dup.freeze
      end

      def sinusoids
        @sinusoids.dup
      end

      def ==(other)
        other.is_a?(Frame) &&
          @sample_rate == other.sample_rate &&
          @sample_count == other.sample_count &&
          @sinusoids == other.sinusoids
      end
      alias eql? ==

      def hash
        [@sample_rate, @sample_count, @sinusoids].hash
      end
    end

    module_function

    def analyze(samples, sample_rate, sinusoid_count)
      if samples.nil? || samples.empty?
        raise InvalidArgumentError, "Samples must not be null or empty."
      end
      if sample_rate <= 0 || sample_rate > MAXIMUM_SAMPLE_RATE
        raise InvalidArgumentError,
              "Sample rate must be in range 1-#{MAXIMUM_SAMPLE_RATE} Hz."
      end

      length = samples.length
      maximum_bins = (length / 2) + 1
      if sinusoid_count < 1 || sinusoid_count > MAXIMUM_SINUSOIDS ||
         sinusoid_count > maximum_bins
        raise InvalidArgumentError, "Invalid sinusoid count for the frame."
      end

      real = Array.new(maximum_bins, 0.0)
      imaginary = Array.new(maximum_bins, 0.0)
      maximum_bins.times do |bin|
        sum_real = 0.0
        sum_imaginary = 0.0
        length.times do |sample|
          angle = -2.0 * Math::PI * bin * sample / length
          value = samples[sample].to_f
          sum_real += value * Math.cos(angle)
          sum_imaginary += value * Math.sin(angle)
        end
        real[bin] = sum_real
        imaginary[bin] = sum_imaginary
      end

      magnitude = Array.new(maximum_bins) { |bin| Math.hypot(real[bin], imaginary[bin]) }
      peaks = []
      maximum_bins.times do |bin|
        left = bin > 0 ? magnitude[bin - 1] : -1.0
        right = bin + 1 < maximum_bins ? magnitude[bin + 1] : -1.0
        if magnitude[bin] > 0.0 && magnitude[bin] >= left && magnitude[bin] >= right
          peaks << bin
        end
      end
      peaks.sort_by! { |bin| [-magnitude[bin], bin] }

      selected = []
      peaks.each do |bin|
        break if selected.length >= sinusoid_count

        near_existing = selected.any? { |existing| (existing - bin).abs <= 1 }
        selected << bin unless near_existing
      end
      if selected.length < sinusoid_count
        peaks.each do |bin|
          break if selected.length >= sinusoid_count

          selected << bin unless selected.include?(bin)
        end
      end

      sinusoids = selected.map do |bin|
        scale = bin.zero? || bin == maximum_bins - 1 ? 1.0 / length : 2.0 / length
        amplitude = magnitude[bin] * scale
        frequency = bin * sample_rate.to_f / length
        phase = Math.atan2(imaginary[bin], real[bin])
        Sinusoid.new(amplitude, frequency, phase)
      end
      Frame.new(sample_rate, length, sinusoids)
    end

    def synthesize(frame)
      raise InvalidArgumentError, "Frame must not be null." if frame.nil?

      sinusoids = frame.sinusoids
      samples = Array.new(frame.sample_count, 0)
      frame.sample_count.times do |sample|
        total = 0.0
        sinusoids.each do |sinusoid|
          angle = (2.0 * Math::PI * sinusoid.frequency_hz * sample / frame.sample_rate) +
                  sinusoid.phase_radians
          total += sinusoid.amplitude * Math.cos(angle)
        end
        rounded = java_round(total)
        samples[sample] = [[SHORT_MIN, rounded].max, SHORT_MAX].min
      end
      samples
    end

    def encode_to(output, frame)
      raise InvalidArgumentError, "Output must not be null." if output.nil?
      raise InvalidArgumentError, "Frame must not be null." if frame.nil?

      UnsignedInteger.new(frame.sample_rate, FREQUENCY_BITS).write_to(output)
      UnsignedInteger.new(frame.sample_count, FREQUENCY_BITS).write_to(output)
      sinusoids = frame.sinusoids
      UnsignedInteger.new(sinusoids.length, COUNT_BITS).write_to(output)
      sinusoids.each do |sinusoid|
        amplitude = java_round([AMPLITUDE_QUANTIZATION_MAX, sinusoid.amplitude].min)
        frequency = java_round(sinusoid.frequency_hz * DECIHERTZ_PER_HERTZ)
        wrapped_phase = sinusoid.phase_radians -
                        (2.0 * Math::PI * ((sinusoid.phase_radians + Math::PI) / FULL_TURN).floor)
        phase = java_round(
          (wrapped_phase + Math::PI) / FULL_TURN * PHASE_QUANTIZATION_MAX
        ) & PHASE_QUANTIZATION_MAX.to_i
        UnsignedInteger.new(amplitude, AMPLITUDE_BITS).write_to(output)
        UnsignedInteger.new(frequency, FREQUENCY_BITS).write_to(output)
        UnsignedInteger.new(phase, PHASE_BITS).write_to(output)
      end
      nil
    end

    def decode_from(input)
      raise InvalidArgumentError, "Input must not be null." if input.nil?

      sample_rate = UnsignedInteger.read_from(input, FREQUENCY_BITS).value
      sample_count = UnsignedInteger.read_from(input, FREQUENCY_BITS).value
      count = UnsignedInteger.read_from(input, COUNT_BITS).value
      if count > MAXIMUM_SINUSOIDS
        raise InvalidArgumentError, "Encoded sinusoid count exceeds the maximum."
      end

      sinusoids = Array.new(count) do
        amplitude = UnsignedInteger.read_from(input, AMPLITUDE_BITS).value.to_f
        frequency = UnsignedInteger.read_from(input, FREQUENCY_BITS).value / DECIHERTZ_PER_HERTZ
        phase_value = UnsignedInteger.read_from(input, PHASE_BITS).value
        phase = (phase_value * FULL_TURN / PHASE_QUANTIZATION_MAX) - Math::PI
        Sinusoid.new(amplitude, frequency, phase)
      end
      Frame.new(sample_rate, sample_count, sinusoids)
    end

    def java_round(value)
      (value + 0.5).floor
    end
    private_class_method :java_round
  end
end
