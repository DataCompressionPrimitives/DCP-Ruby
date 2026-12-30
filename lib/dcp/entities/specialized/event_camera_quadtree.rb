# frozen_string_literal: true

require_relative "../../errors"
require_relative "../../util"
require_relative "quadtree"

module DCP
  module EventCameraQuadtree
    class Event
      attr_reader :x, :y, :timestamp, :polarity

      def initialize(x, y, timestamp, polarity)
        @x = x
        @y = y
        @timestamp = timestamp
        @polarity = polarity ? true : false
        freeze
      end

      def ==(other)
        other.is_a?(Event) && @x == other.x && @y == other.y &&
          @timestamp == other.timestamp && @polarity == other.polarity
      end
      alias eql? ==

      def hash
        [@x, @y, @timestamp, @polarity].hash
      end

      def inspect
        "#<DCP::EventCameraQuadtree::Event x=#{@x} y=#{@y} timestamp=#{@timestamp} polarity=#{@polarity}>"
      end
    end

    class Result
      attr_reader :width, :height, :minimum_block_size, :maximum_block_size,
                  :block_x, :block_y, :block_size, :block_event_counts,
                  :block_first_timestamp, :event_x, :event_y, :timestamp_deltas,
                  :polarity

      def initialize(width, height, minimum_block_size, maximum_block_size,
                     block_x, block_y, block_size, block_event_counts,
                     block_first_timestamp, event_x, event_y, timestamp_deltas, polarity)
        @width = width
        @height = height
        @minimum_block_size = minimum_block_size
        @maximum_block_size = maximum_block_size
        @block_x = block_x.dup.freeze
        @block_y = block_y.dup.freeze
        @block_size = block_size.dup.freeze
        @block_event_counts = block_event_counts.dup.freeze
        @block_first_timestamp = block_first_timestamp.dup.freeze
        @event_x = event_x.dup.freeze
        @event_y = event_y.dup.freeze
        @timestamp_deltas = timestamp_deltas.dup.freeze
        @polarity = polarity.dup.freeze
        freeze
      end

      def block_count
        @block_x.length
      end

      def event_count
        @event_x.length
      end
    end

    module_function

    def encode(events, width, height, minimum_block_size, maximum_block_size)
      raise InvalidArgumentError, "Events must not be null." if events.nil?

      events.each do |event|
        raise InvalidArgumentError, "Event must not be null." if event.nil?
        if event.x < 0 || event.x >= width || event.y < 0 || event.y >= height
          raise InvalidArgumentError, "Event coordinates are outside the sensor."
        end
      end

      blocks = Quadtree.partition(
        width, height, minimum_block_size, maximum_block_size,
        ->(block) { contains_event?(events, block) }
      )
      assigned = Array.new(blocks.length) { [] }
      events.each do |event|
        block_index = find_block(blocks, event.x, event.y)
        raise InvalidArgumentError, "No quadtree block contains an event." if block_index.negative?

        assigned[block_index] << event
      end

      block_x = Array.new(blocks.length, 0)
      block_y = Array.new(blocks.length, 0)
      block_sizes = Array.new(blocks.length, 0)
      counts = Array.new(blocks.length, 0)
      first_timestamps = Array.new(blocks.length, 0)
      event_x = Array.new(events.length, 0)
      event_y = Array.new(events.length, 0)
      deltas = Array.new(events.length, 0)
      polarities = Array.new(events.length, false)
      write = 0
      blocks.each_with_index do |definition, block_index|
        block_x[block_index] = definition.x
        block_y[block_index] = definition.y
        block_sizes[block_index] = definition.size
        block_events = assigned[block_index]
        sorted = block_events.each_with_index.sort_by { |event, index| [event.timestamp, index] }.map(&:first)
        counts[block_index] = sorted.length
        next if sorted.empty?

        first_timestamps[block_index] = sorted[0].timestamp
        previous = 0
        sorted.each do |event|
          event_x[write] = event.x
          event_y[write] = event.y
          deltas[write] = BitUtil.to_signed_64(event.timestamp - previous)
          polarities[write] = event.polarity ? true : false
          previous = event.timestamp
          write += 1
        end
      end
      Result.new(
        width, height, minimum_block_size, maximum_block_size,
        block_x, block_y, block_sizes, counts, first_timestamps,
        event_x, event_y, deltas, polarities
      )
    end

    def decode(result)
      raise InvalidArgumentError, "Result must not be null." if result.nil?

      events = []
      read = 0
      result.block_count.times do |block|
        timestamp = 0
        result.block_event_counts[block].times do
          timestamp = BitUtil.to_signed_64(timestamp + result.timestamp_deltas[read])
          events << Event.new(
            result.event_x[read], result.event_y[read], timestamp, result.polarity[read]
          )
          read += 1
        end
      end
      events
    end

    def contains_event?(events, block)
      events.any? do |event|
        event.x >= block.x && event.x < block.x + block.size &&
          event.y >= block.y && event.y < block.y + block.size
      end
    end
    private_class_method :contains_event?

    def find_block(blocks, x, y)
      blocks.each_with_index do |block, index|
        if x >= block.x && x < block.x + block.size && y >= block.y && y < block.y + block.size
          return index
        end
      end
      -1
    end
    private_class_method :find_block
  end
end
