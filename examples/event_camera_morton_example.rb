# frozen_string_literal: true

require "dcp"

module DCP
  module Examples
    # Sparse event-camera stream with Morton ordering and quadtree timestamp deltas.
    class EventCameraMortonExample
      WIDTH = 64
      HEIGHT = 64
      EVENT_COUNT = 512
      PREFIX_EVENTS = 64
      MINIMUM_BLOCK = 4
      MAXIMUM_BLOCK = 32
      TIME_RESOLUTION_BITS = 10
      RAW_BYTES_PER_EVENT = (4 * 2) + 8 + 1
      EVENT_CLUSTERS = 4
      CLUSTER_SPACING = 12
      CLUSTER_JITTER = 3
      TIME_STEP = 4

      Result = Struct.new(
        :event_count, :block_count, :temporal_prefix_distance,
        :morton_prefix_distance, :raw_bytes, :encoded_bytes, :round_trip,
        keyword_init: true
      )

      class << self
        def run
          events = generate_events
          temporal = events.each_with_index
                           .sort_by { |event, index| [event.timestamp, index] }
                           .map(&:first)
          temporal_prefix_distance = average_prefix_distance(temporal)
          morton = morton_order(events)
          morton_prefix_distance = average_prefix_distance(morton)
          encoded = EventCameraQuadtree.encode(
            morton, WIDTH, HEIGHT, MINIMUM_BLOCK, MAXIMUM_BLOCK
          )
          decoded = EventCameraQuadtree.decode(encoded)
          round_trip = same_event_multiset(events, decoded)
          encoded_bytes = estimate_serialized_bytes(encoded)

          Result.new(
            event_count: events.length,
            block_count: encoded.block_count,
            temporal_prefix_distance: temporal_prefix_distance,
            morton_prefix_distance: morton_prefix_distance,
            raw_bytes: events.length * RAW_BYTES_PER_EVENT,
            encoded_bytes: encoded_bytes,
            round_trip: round_trip
          ).freeze
        end

        def generate_events
          events = []
          jitter = (CLUSTER_JITTER * 2) + 1
          EVENT_COUNT.times do |index|
            cluster = index % EVENT_CLUSTERS
            drift = index / 32
            center_x = (CLUSTER_SPACING + (cluster * CLUSTER_SPACING) + drift) % WIDTH
            center_y = (18 + ((cluster * 11) % 24) + (drift / 2)) % HEIGHT
            x = clamp(center_x + ((index * 7) % jitter) - CLUSTER_JITTER, 0, WIDTH - 1)
            y = clamp(center_y + ((index * 11) % jitter) - CLUSTER_JITTER, 0, HEIGHT - 1)
            timestamp = (index * TIME_STEP) + ((index * 13) % 5)
            events << EventCameraQuadtree::Event.new(
              x, y, timestamp, (index & 1).zero?
            )
          end
          events
        end

        def morton_order(events)
          maximum_timestamp = 0
          events.each do |event|
            maximum_timestamp = event.timestamp if event.timestamp > maximum_timestamp
          end
          time_maximum = (1 << TIME_RESOLUTION_BITS) - 1
          x = []
          y = []
          time = []
          events.each do |event|
            x << event.x
            y << event.y
            time << if maximum_timestamp.zero?
                      0
                    else
                      java_round(
                        event.timestamp.to_f / maximum_timestamp * time_maximum
                      )
                    end
          end
          order = Morton3D.sort_order(x, y, time)
          order.map { |index| events[index] }
        end

        def average_prefix_distance(events)
          limit = [PREFIX_EVENTS, events.length].min
          return 0.0 if limit < 2

          total = 0.0
          (1...limit).each do |index|
            total += (events[index].x - events[index - 1].x).abs.to_f
            total += (events[index].y - events[index - 1].y).abs.to_f
          end
          total / (limit - 1)
        end

        def same_event_multiset(expected, actual)
          return false if expected.length != actual.length

          left = sorted_copy(expected)
          right = sorted_copy(actual)
          left.zip(right).all? do |first, second|
            first.x == second.x &&
              first.y == second.y &&
              first.timestamp == second.timestamp &&
              first.polarity == second.polarity
          end
        end

        def estimate_serialized_bytes(result)
          output = ByteArrayBitOutputStream.new
          Base128Varint.write_unsigned(output, result.width)
          Base128Varint.write_unsigned(output, result.height)
          Base128Varint.write_unsigned(output, result.minimum_block_size)
          Base128Varint.write_unsigned(output, result.maximum_block_size)
          Base128Varint.write_unsigned(output, result.block_count)
          Base128Varint.write_unsigned(output, result.event_count)
          result.block_count.times do |block|
            Base128Varint.write_unsigned(output, result.block_x[block])
            Base128Varint.write_unsigned(output, result.block_y[block])
            Base128Varint.write_unsigned(output, result.block_size[block])
            Base128Varint.write_unsigned(output, result.block_event_counts[block])
            Base128Varint.write_unsigned(output, result.block_first_timestamp[block])
          end
          result.event_count.times do |index|
            Base128Varint.write_unsigned(output, result.event_x[index])
            Base128Varint.write_unsigned(output, result.event_y[index])
            Base128Varint.write_unsigned(output, result.timestamp_deltas[index])
            output.write_bit(result.polarity[index] ? Bit::TRUE : Bit::FALSE)
          end
          output.flush_bits
          output.to_bytes.bytesize
        end

        private

        def sorted_copy(events)
          events.each_with_index
                .sort_by { |event, index| [event.timestamp, event.x, event.y, index] }
                .map(&:first)
        end

        def clamp(value, minimum, maximum)
          [[minimum, value].max, maximum].min
        end

        def java_round(value)
          (value + 0.5).floor
        end
      end
    end
  end
end
