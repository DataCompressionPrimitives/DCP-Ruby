# frozen_string_literal: true

require_relative "../../errors"
require_relative "../../io"
require_relative "bit_stream_transform"

module DCP
  # Composes zero or more transform stages ahead of a terminal codec.
  #
  # Encoding applies transforms in list order and then encodes the final transformed stream with
  # the terminal codec. Decoding first invokes the terminal codec and then applies the inverse
  # transforms in reverse order.
  class ChainedBitStreamCodec
    attr_reader :terminal, :transforms

    def initialize(terminal, stages = [], *more_stages)
      raise InvalidArgumentError, "Terminal codec must not be null." if terminal.nil?
      raise InvalidArgumentError, "Transform stages must not be null." if stages.nil?

      raw_stages =
        if transform_like?(stages)
          [stages, *more_stages]
        else
          unless more_stages.empty?
            raise InvalidArgumentError, "Transform stages must not be null."
          end
          unless stages.respond_to?(:each)
            raise InvalidArgumentError, "Transform stages must be an enumerable of transforms."
          end
          stages.to_a
        end

      @terminal = terminal
      @transforms = raw_stages.map do |stage|
        if stage.nil?
          raise InvalidArgumentError, "Transform stage must not be null."
        end
        unless transform_like?(stage)
          raise InvalidArgumentError, "Transform stage must implement forward and inverse."
        end

        stage
      end.freeze
    end

    def stage_count
      @transforms.size
    end
    alias size stage_count
    alias length stage_count

    def encode_to(output, input, hint)
      if output.nil? || input.nil?
        raise InvalidArgumentError, "Output and input streams must not be null."
      end

      if @transforms.empty?
        @terminal.encode_to(output, input, hint)
        return nil
      end

      current = input
      @transforms.each do |stage|
        bytes = pipe(current, hint) { |stage_output, stage_input, stage_hint| stage.forward(stage_output, stage_input, stage_hint) }
        current = ByteArrayBitInputStream.new(bytes)
      end
      @terminal.encode_to(output, current, hint)
      nil
    end

    def decode_from(input, output, hint)
      if input.nil? || output.nil?
        raise InvalidArgumentError, "Input and output streams must not be null."
      end

      if @transforms.empty?
        @terminal.decode_from(input, output, hint)
        return nil
      end

      terminal_bytes = pipe(input, hint) do |decoded_output, encoded_input, decode_hint|
        @terminal.decode_from(encoded_input, decoded_output, decode_hint)
      end
      current = ByteArrayBitInputStream.new(terminal_bytes)
      (@transforms.size - 1).downto(1) do |index|
        stage = @transforms[index]
        bytes = pipe(current, hint) do |stage_output, stage_input, stage_hint|
          stage.inverse(stage_output, stage_input, stage_hint)
        end
        current = ByteArrayBitInputStream.new(bytes)
      end
      @transforms.first.inverse(output, current, hint)
      nil
    end

    private

    def transform_like?(value)
      value.respond_to?(:forward) && value.respond_to?(:inverse)
    end

    def pipe(input, hint)
      output = ByteArrayBitOutputStream.new
      yield output, input, hint
      output.to_bytes
    end
  end
end
