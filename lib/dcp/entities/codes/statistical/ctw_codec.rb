# frozen_string_literal: true

require_relative "base"

module DCP
  class CtwCodec
    include ByteCodec

    PROBABILITY_SCALE = 65_536.0
    BINARY_TOTAL = 65_536
    HALF_LOG = Math.log(0.5)

    class Node
      attr_accessor :zero_count, :one_count, :log_kt, :log_pw, :child_zero, :child_one

      def initialize
        @zero_count = 0
        @one_count = 0
        @log_kt = 0.0
        @log_pw = 0.0
        @child_zero = nil
        @child_one = nil
      end
    end

    class Model
      attr_reader :depth, :root

      def initialize(depth)
        @depth = depth
        @root = Node.new
        @path = Array.new(depth + 1)
        @saved_zero = Array.new(depth + 1, 0)
        @saved_one = Array.new(depth + 1, 0)
        @saved_log_kt = Array.new(depth + 1, 0.0)
        @saved_log_pw = Array.new(depth + 1, 0.0)
      end

      def prepare_path(history)
        @path[0] = @root
        node = @root
        (1..@depth).each do |depth_index|
          branch = (history >> (depth_index - 1)) & 1
          if branch.zero?
            child = node.child_zero
            if child.nil?
              child = Node.new
              node.child_zero = child
            end
          else
            child = node.child_one
            if child.nil?
              child = Node.new
              node.child_one = child
            end
          end
          @path[depth_index] = child
          node = child
        end
      end

      def candidate_log_pw(bit)
        save_path
        apply_update(bit)
        result = @root.log_pw
        restore_path
        result
      end

      def commit(bit)
        apply_update(bit)
      end

      private

      def save_path
        (0..@depth).each do |depth_index|
          node = @path[depth_index]
          @saved_zero[depth_index] = node.zero_count
          @saved_one[depth_index] = node.one_count
          @saved_log_kt[depth_index] = node.log_kt
          @saved_log_pw[depth_index] = node.log_pw
        end
      end

      def restore_path
        (0..@depth).each do |depth_index|
          node = @path[depth_index]
          node.zero_count = @saved_zero[depth_index]
          node.one_count = @saved_one[depth_index]
          node.log_kt = @saved_log_kt[depth_index]
          node.log_pw = @saved_log_pw[depth_index]
        end
      end

      def apply_update(bit)
        (0..@depth).each do |depth_index|
          node = @path[depth_index]
          total = node.zero_count + node.one_count
          old_count = bit.zero? ? node.zero_count : node.one_count
          node.log_kt += Math.log(old_count + 0.5) - Math.log(total + 1.0)
          if bit.zero?
            node.zero_count += 1
          else
            node.one_count += 1
          end
        end
        @depth.downto(0) do |depth_index|
          node = @path[depth_index]
          if depth_index == @depth
            node.log_pw = node.log_kt
          else
            child_zero_log_pw = node.child_zero.nil? ? 0.0 : node.child_zero.log_pw
            child_one_log_pw = node.child_one.nil? ? 0.0 : node.child_one.log_pw
            node.log_pw = CtwCodec.log_add_exp(
              HALF_LOG + node.log_kt,
              HALF_LOG + child_zero_log_pw + child_one_log_pw
            )
          end
        end
      end
    end

    class << self
      def log_add_exp(first, second)
        return second if first == -Float::INFINITY
        return first if second == -Float::INFINITY

        maximum = [first, second].max
        maximum + log1p(Math.exp(-(first - second).abs))
      end

      def log1p(value)
        if value.abs < 1.0e-4
          squared = value * value
          value * (1.0 - (value / 2.0) + (squared / 3.0) -
                   ((squared * value) / 4.0) + ((squared * squared) / 5.0))
        else
          Math.log(1.0 + value)
        end
      end

      def scaled_zero_probability(before_log_pw, zero_log_pw)
        probability_zero = Math.exp(zero_log_pw - before_log_pw)
        if probability_zero.nan? || probability_zero <= 0.0
          probability_zero = 1.0 / PROBABILITY_SCALE
        elsif probability_zero >= 1.0
          probability_zero = 1.0 - (1.0 / PROBABILITY_SCALE)
        end
        scaled = (probability_zero * PROBABILITY_SCALE + 0.5).floor
        scaled = 1 if scaled < 1
        scaled = BINARY_TOTAL - 1 if scaled >= BINARY_TOTAL
        scaled
      end
    end

    attr_reader :depth

    def initialize(depth: 8)
      if depth < 1 || depth > 12
        raise InvalidArgumentError, "CTW depth must be in range 1-12. Depth: #{depth}"
      end

      @depth = depth
    end

    def encode_to(output, input, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "CTW")
      return nil if length.zero?

      BitStreamCodecSupport.write_unsigned(output, @depth, 8)
      model = Model.new(@depth)
      encoder = ArithmeticCodingEngine::Encoder.new(output)
      history_mask = (1 << @depth) - 1
      history = 0
      length.times do
        input_byte = input.read_byte & 0xFF
        7.downto(0) do |bit_index|
          bit = (input_byte >> bit_index) & 1
          model.prepare_path(history)
          before = model.root.log_pw
          zero_after = model.candidate_log_pw(0)
          model.candidate_log_pw(1)
          zero_weight = self.class.scaled_zero_probability(before, zero_after)
          if bit.zero?
            encoder.encode(0, zero_weight, BINARY_TOTAL)
          else
            encoder.encode(zero_weight, BINARY_TOTAL, BINARY_TOTAL)
          end
          model.commit(bit)
          history = ((history << 1) | bit) & history_mask
        end
      end
      encoder.finish
      BitStreamCodecSupport.write_unsigned(output, 0, 32)
      nil
    end

    def decode_from(input, output, hint)
      length = BitStreamCodecSupport.checked_int_length(hint, "CTW")
      return nil if length.zero?

      stream_depth = BitStreamCodecSupport.read_unsigned(input, 8)
      if stream_depth < 1 || stream_depth > 12
        raise InvalidArgumentError, "CTW depth out of range. Depth: #{stream_depth}"
      end
      model = Model.new(stream_depth)
      decoder = ArithmeticCodingEngine::Decoder.new(input)
      history_mask = (1 << stream_depth) - 1
      history = 0
      length.times do
        value = 0
        8.times do
          model.prepare_path(history)
          before = model.root.log_pw
          zero_after = model.candidate_log_pw(0)
          model.candidate_log_pw(1)
          zero_weight = self.class.scaled_zero_probability(before, zero_after)
          symbol_value = decoder.value(BINARY_TOTAL)
          if symbol_value < zero_weight
            bit = 0
            decoder.update(0, zero_weight, BINARY_TOTAL)
          else
            bit = 1
            decoder.update(zero_weight, BINARY_TOTAL, BINARY_TOTAL)
          end
          model.commit(bit)
          history = ((history << 1) | bit) & history_mask
          value = (value << 1) | bit
        end
        output.write_byte(value)
      end
      nil
    end
  end
end
