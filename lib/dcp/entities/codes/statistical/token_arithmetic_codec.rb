# frozen_string_literal: true

require_relative "base"

module DCP
  module TokenDistribution
    def self.===(object)
      object.respond_to?(:probability)
    end
  end

  class TokenArithmeticHint
    attr_reader :token_count, :alphabet_size, :distribution

    def initialize(token_count = nil, alphabet_size = nil, distribution = nil, **kwargs)
      token_count = kwargs[:token_count] if kwargs.key?(:token_count)
      alphabet_size = kwargs[:alphabet_size] if kwargs.key?(:alphabet_size)
      distribution = kwargs[:distribution] if kwargs.key?(:distribution)
      unless token_count.is_a?(Integer) && token_count >= 0
        raise InvalidArgumentError, "Token count must be non-negative: #{token_count}"
      end
      unless alphabet_size.is_a?(Integer) && alphabet_size >= 1 && alphabet_size <= 256
        raise InvalidArgumentError, "Alphabet size must be in range 1-256: #{alphabet_size}"
      end
      if distribution.nil?
        raise InvalidArgumentError, "Token distribution must not be null."
      end
      unless distribution.respond_to?(:probability)
        raise InvalidArgumentError,
              "Token distribution must implement probability(position, token)."
      end

      @token_count = token_count
      @alphabet_size = alphabet_size
      @distribution = distribution
      freeze
    end

    def ==(other)
      other.is_a?(TokenArithmeticHint) &&
        @token_count == other.token_count &&
        @alphabet_size == other.alphabet_size &&
        @distribution == other.distribution
    end
    alias eql? ==

    def hash
      [@token_count, @alphabet_size, @distribution].hash
    end
  end

  Hint = TokenArithmeticHint unless const_defined?(:Hint, false)

  class TokenArithmeticCodec
    include ByteCodec

    Hint = DCP::TokenArithmeticHint
    TokenDistribution = DCP::TokenDistribution

    SCALE_BITS = 12
    TOTAL = 1 << SCALE_BITS

    def encode_to(output, input, hint)
      validate_streams(output, input, hint)
      return nil if hint.token_count.zero?

      encoder = ArithmeticCodingEngine::Encoder.new(output)
      hint.token_count.times do |position|
        token = input.read_byte & 0xFF
        if token >= hint.alphabet_size
          raise InvalidArgumentError,
                "Token #{token} exceeds alphabet size #{hint.alphabet_size}"
        end
        cumulative, frequencies = build_table(hint, position)
        if frequencies[token].zero?
          raise InvalidArgumentError,
                "Token #{token} has zero probability at position #{position}"
        end
        encoder.encode(cumulative[token], cumulative[token] + frequencies[token], TOTAL)
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, 32)
      nil
    end

    def decode_from(input, output, hint)
      validate_streams(output, input, hint)
      return nil if hint.token_count.zero?

      decoder = ArithmeticCodingEngine::Decoder.new(input)
      hint.token_count.times do |position|
        cumulative, frequencies = build_table(hint, position)
        value = decoder.value(TOTAL)
        token = 0
        while token < hint.alphabet_size - 1 &&
              value >= cumulative[token] + frequencies[token]
          token += 1
        end
        if frequencies[token].zero?
          raise InvalidArgumentError, "Token arithmetic table has no symbol for value."
        end
        decoder.update(cumulative[token], cumulative[token] + frequencies[token], TOTAL)
        output.write_byte(token)
      end
      nil
    end

    def encode(data, hint = nil)
      raw = normalize_bytes(data, "Tokens")
      output = ByteArrayBitOutputStream.new
      encode_to(output, ByteArrayBitInputStream.new(raw), hint)
      output.to_bytes
    end

    def decode(data, hint = nil)
      raw = normalize_bytes(data, "Encoded data")
      output = ByteArrayBitOutputStream.new
      decode_from(ByteArrayBitInputStream.new(raw), output, hint)
      output.to_bytes
    end

    private

    def validate_streams(output, input, hint)
      if output.nil? || input.nil?
        raise InvalidArgumentError, "Output and input streams must not be null."
      end
      if hint.nil?
        raise InvalidArgumentError, "Token arithmetic hint must not be null."
      end
      unless hint.respond_to?(:token_count) && hint.respond_to?(:alphabet_size) &&
             hint.respond_to?(:distribution)
        raise InvalidArgumentError, "Token arithmetic hint must be a TokenArithmeticHint."
      end
    end

    def build_table(hint, position)
      alphabet_size = hint.alphabet_size
      probabilities = Array.new(alphabet_size, 0.0)
      total_probability = 0.0
      alphabet_size.times do |token|
        raw_probability = hint.distribution.probability(position, token)
        probability = raw_probability.is_a?(Numeric) ? raw_probability.to_f : nil
        if probability.nil? || !probability.finite? || probability.negative?
          raise InvalidArgumentError,
                "Invalid token probability at position #{position} token #{token}: " \
                "#{raw_probability}"
        end
        probabilities[token] = probability
        total_probability += probability
      end
      unless total_probability > 0.0
        raise InvalidArgumentError, "Token distribution has zero total mass."
      end
      frequencies = Array.new(alphabet_size, 0)
      total = 0
      alphabet_size.times do |token|
        next unless probabilities[token] > 0.0

        scaled = probabilities[token] / total_probability * TOTAL
        frequencies[token] = [1, (scaled + 0.5).floor].max
        total += frequencies[token]
      end
      while total > TOTAL
        largest = 0
        (1...alphabet_size).each do |token|
          largest = token if frequencies[token] > frequencies[largest]
        end
        if frequencies[largest] <= 1
          raise InvalidArgumentError, "Unable to normalize token distribution."
        end
        frequencies[largest] -= 1
        total -= 1
      end
      while total < TOTAL
        largest = 0
        (1...alphabet_size).each do |token|
          largest = token if frequencies[token] > frequencies[largest]
        end
        if frequencies[largest].zero?
          frequencies[largest] = 1
        else
          frequencies[largest] += 1
        end
        total += 1
      end
      cumulative = Array.new(alphabet_size, 0)
      running = 0
      alphabet_size.times do |token|
        cumulative[token] = running
        running += frequencies[token]
      end
      [cumulative, frequencies]
    end
  end
end
