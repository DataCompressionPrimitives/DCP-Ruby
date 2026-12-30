# frozen_string_literal: true

module DCP
  class StartStopInteger
    LONG_MAX = (1 << 63) - 1

    attr_reader :value, :step_bits

    def initialize(value = 0, step_bits = nil, *extra_step_bits, **kwargs)
      value = kwargs[:value] if kwargs.key?(:value)
      step_bits = kwargs[:step_bits] if kwargs.key?(:step_bits)

      if value.is_a?(Array)
        resolved_steps = self.class.resolve_step_bits(value, [])
        actual_value = 0
      else
        actual_value = value
        resolved_steps = self.class.resolve_step_bits(step_bits, extra_step_bits)
      end

      self.class.validate_value(actual_value)
      widths, minimums, maximums = self.class.build_stages(resolved_steps)
      if actual_value > maximums[-1]
        raise InvalidArgumentError,
              "Value does not fit in Start-Stop stages. Value: #{actual_value} " \
              "Maximum: #{maximums[-1]}"
      end

      @value = actual_value
      @step_bits = resolved_steps
      @widths = widths
      @minimums = minimums
      @maximums = maximums
    end

    def self.validate_value(value)
      raise InvalidArgumentError, "Unsigned numbers cannot be negative. Value: #{value}" if value.negative?
      if value > LONG_MAX
        raise InvalidArgumentError, "Value cannot be greater than Maximum: #{LONG_MAX}. Value: #{value}"
      end
    end

    def self.resolve_step_bits(step_bits, extra_step_bits)
      resolved =
        if step_bits.nil?
          extra_step_bits.dup
        elsif step_bits.is_a?(Integer)
          [step_bits] + extra_step_bits
        else
          step_bits.to_a + extra_step_bits
        end
      raise InvalidArgumentError, "At least one step width is required." if resolved.empty?

      resolved.freeze
    end

    def self.build_stages(step_bits)
      raise InvalidArgumentError, "At least one step width is required." if step_bits.empty?

      widths = []
      minimums = []
      maximums = []
      cumulative_width = 0
      cumulative_offset = 0
      stage_count = step_bits.length
      step_bits.each_with_index do |step, stage_index|
        raise InvalidArgumentError, "Step width cannot be negative. Step: #{step}" if step < 0

        if cumulative_width + step > 63
          raise InvalidArgumentError,
                "Cumulative width cannot exceed 63. Width: #{cumulative_width + step}"
        end

        cumulative_width += step
        widths << cumulative_width
        minimums << cumulative_offset
        last_stage = stage_index == stage_count - 1
        if cumulative_width == 63
          unless last_stage
            raise InvalidArgumentError, "A non-final Start-Stop stage cannot have width 63."
          end
          maximums << LONG_MAX
        else
          range_size = 1 << cumulative_width
          minimum = cumulative_offset
          unless last_stage
            cumulative_offset = minimum + range_size
            if cumulative_offset > LONG_MAX
              raise InvalidArgumentError, "Start-Stop stage ranges overflow."
            end
          end
          maximum = minimum + range_size - 1
          if maximum > LONG_MAX
            raise InvalidArgumentError, "Start-Stop stage ranges overflow."
          end
          maximums << maximum
        end
      end
      [widths.freeze, minimums.freeze, maximums.freeze]
    end

    def self.prefix_length(stage_index, stage_count)
      stage_index == stage_count - 1 ? stage_count - 1 : stage_index + 1
    end

    def self.size_in_bits_for_value(value, step_bits = nil, *extra_step_bits, **kwargs)
      value = kwargs[:value] if kwargs.key?(:value)
      step_bits = kwargs[:step_bits] if kwargs.key?(:step_bits)
      resolved = resolve_step_bits(step_bits, extra_step_bits)
      validate_value(value)
      widths, _minimums, maximums = build_stages(resolved)
      if value > maximums[-1]
        raise InvalidArgumentError,
              "Value does not fit in Start-Stop stages. Value: #{value} Maximum: #{maximums[-1]}"
      end

      stage_index = 0
      stage_index += 1 while value > maximums[stage_index]
      prefix_length(stage_index, resolved.length) + widths[stage_index]
    end

    def self.read_from(bit_input_stream, step_bits = nil, *extra_step_bits, **kwargs)
      step_bits = kwargs[:step_bits] if kwargs.key?(:step_bits)
      resolved = resolve_step_bits(step_bits, extra_step_bits)
      widths, minimums, maximums = build_stages(resolved)
      stage_count = resolved.length
      if stage_count == 1
        stage_index = 0
      else
        zero_count = 0
        found_one = false
        while zero_count < stage_count - 1
          if bit_input_stream.read_bit.true?
            found_one = true
            break
          end
          zero_count += 1
        end
        if found_one
          raise InvalidArgumentError, "Invalid Start-Stop prefix." if zero_count >= stage_count - 1

          stage_index = zero_count
        else
          stage_index = stage_count - 1
        end
      end
      data_value = BitUtil.read_unsigned_long(bit_input_stream, widths[stage_index])
      if data_value > LONG_MAX - minimums[stage_index]
        raise InvalidArgumentError, "Start-Stop decoded value out of range."
      end

      decoded_value = minimums[stage_index] + data_value
      if decoded_value.negative? || decoded_value > maximums[stage_index]
        raise InvalidArgumentError, "Start-Stop decoded value out of range."
      end

      new(decoded_value, resolved)
    end

    def size_in_bits
      self.class.size_in_bits_for_value(@value, @step_bits)
    end

    def write_to(bit_output_stream)
      stage_index = find_stage(@value)
      stage_count = @step_bits.length
      prefix = self.class.prefix_length(stage_index, stage_count)
      if stage_index == stage_count - 1
        prefix.times { bit_output_stream.write_bit(Bit::FALSE) }
      else
        (prefix - 1).times { bit_output_stream.write_bit(Bit::FALSE) }
        bit_output_stream.write_bit(Bit::TRUE)
      end
      data_value = @value - @minimums[stage_index]
      BitUtil.write_unsigned_long(bit_output_stream, data_value, @widths[stage_index])
      nil
    end

    def to_s
      @value.to_s
    end

    def inspect
      "DCP::StartStopInteger(#{@value}, #{@step_bits.inspect})"
    end

    def ==(other)
      case other
      when StartStopInteger
        @value == other.value
      when Numeric
        @value == other
      else
        false
      end
    end
    alias eql? ==

    def hash
      @value.hash
    end

    private

    def find_stage(value)
      @maximums.each_with_index do |maximum, stage_index|
        return stage_index if value <= maximum
      end
      raise InvalidArgumentError, "Value does not fit in Start-Stop stages."
    end
  end
end
