# frozen_string_literal: true

require_relative "../../errors"
require_relative "../../io"
require_relative "bit_stream_transform"
require_relative "chained_bit_stream_codec"

module DCP
  # Self-describing DAG frame codec for transform pipelines (DGPH header).
  class TransformGraphCodec
    MAGIC = "DGPH".b.freeze
    VERSION = 1
    MAGIC_BYTES = MAGIC.bytesize
    VERSION_BYTES = 1
    MAXIMUM_NODES = 1024

    # Named transform node.
    class Node
      attr_reader :id, :transform

      def initialize(id, transform)
        if id.nil? || !id.is_a?(String) || id.empty?
          raise InvalidArgumentError, "Node id must not be null or empty."
        end
        raise InvalidArgumentError, "Node transform must not be null." if transform.nil?

        id_bytes = id.encode(Encoding::UTF_8)
        if id_bytes.bytesize > 0xFFFF
          raise InvalidArgumentError, "Node id is too long for the graph header."
        end

        @id = id.dup.freeze
        @transform = transform
        freeze
      end
    end

    TransformNode = Node

    attr_reader :terminal, :nodes

    def initialize(terminal, nodes)
      raise InvalidArgumentError, "Terminal codec must not be null." if terminal.nil?
      raise InvalidArgumentError, "Node list must not be null." if nodes.nil?
      unless nodes.respond_to?(:to_a)
        raise InvalidArgumentError, "Node list must be an enumerable."
      end

      node_list = nodes.to_a
      if node_list.size > MAXIMUM_NODES
        raise InvalidArgumentError, "Graph node count exceeds maximum: #{MAXIMUM_NODES}"
      end

      registry = {}
      copy = node_list.map do |node|
        raise InvalidArgumentError, "Graph node must not be null." if node.nil?
        unless node.respond_to?(:id) && node.respond_to?(:transform)
          raise InvalidArgumentError, "Graph node must have an id and transform."
        end
        raise InvalidArgumentError, "Graph node transform must not be null." if node.transform.nil?
        if registry.key?(node.id)
          raise InvalidArgumentError, "Duplicate graph node id: #{node.id}"
        end

        registry[node.id] = node
        node
      end

      @terminal = terminal
      @nodes = copy.freeze
      @registry = registry.freeze
    end

    def node_count
      @nodes.size
    end
    alias size node_count
    alias length node_count

    def encode_to(output, input, hint)
      if output.nil? || input.nil?
        raise InvalidArgumentError, "Output and input streams must not be null."
      end

      write_header(output)
      chain = ChainedBitStreamCodec.new(@terminal, @nodes.map(&:transform))
      chain.encode_to(output, input, hint)
      nil
    end

    def decode_from(input, output, hint)
      if input.nil? || output.nil?
        raise InvalidArgumentError, "Input and output streams must not be null."
      end

      decoded_nodes = read_header(input)
      chain = ChainedBitStreamCodec.new(@terminal, decoded_nodes.map(&:transform))
      chain.decode_from(input, output, hint)
      nil
    end

    private

    def write_header(output)
      output.write_bytes(MAGIC)
      output.write_byte(VERSION)
      write_unsigned_short(output, @nodes.size)
      write_unsigned_short(output, [@nodes.size - 1, 0].max)
      @nodes.each do |node|
        id_bytes = node.id.encode(Encoding::UTF_8).b
        write_unsigned_short(output, id_bytes.bytesize)
        output.write_bytes(id_bytes)
      end
      (@nodes.size - 1).times do |index|
        write_unsigned_short(output, index)
        write_unsigned_short(output, index + 1)
      end
      nil
    end

    def read_header(input)
      begin
        magic = input.read_bytes(MAGIC_BYTES)
        raise InvalidArgumentError, "Invalid transform graph magic." unless magic == MAGIC

        version = input.read_byte & 0xFF
        unless version == VERSION
          raise InvalidArgumentError, "Unsupported transform graph version: #{version}"
        end

        node_count = read_unsigned_short(input)
        unless node_count >= 0 && node_count <= MAXIMUM_NODES
          raise InvalidArgumentError, "Transform graph node count out of range: #{node_count}"
        end

        edge_count = read_unsigned_short(input)
        expected_edges = node_count.zero? ? 0 : node_count - 1
        if edge_count != expected_edges
          raise InvalidArgumentError,
                "Transform graph must contain #{expected_edges} edges for #{node_count} nodes. " \
                "Edges: #{edge_count}"
        end
        return [] if node_count.zero?

        ids = []
        node_count.times do
          id_length = read_unsigned_short(input)
          raise InvalidArgumentError, "Transform graph node id is empty." if id_length <= 0

          id_bytes = input.read_bytes(id_length)
          node_id = id_bytes.force_encoding(Encoding::UTF_8).scrub
          if ids.include?(node_id)
            raise InvalidArgumentError, "Duplicate transform graph node id: #{node_id}"
          end

          ids << node_id
        end

        next_indices = Array.new(node_count, -1)
        in_degree = Array.new(node_count, 0)
        edge_count.times do
          from = read_unsigned_short(input)
          to = read_unsigned_short(input)
          if from.negative? || from >= node_count || to.negative? || to >= node_count || from == to
            raise InvalidArgumentError, "Transform graph edge index is invalid."
          end
          if next_indices[from] != -1
            raise InvalidArgumentError, "Transform graph node has multiple outgoing edges."
          end

          next_indices[from] = to
          in_degree[to] += 1
          if in_degree[to] > 1
            raise InvalidArgumentError, "Transform graph node has multiple incoming edges."
          end
        end
      rescue InvalidStateError
        raise InvalidArgumentError, "Truncated transform graph header."
      end

      resolve_nodes(ids, next_indices, in_degree)
    end

    def resolve_nodes(ids, next_indices, in_degree)
      node_count = ids.size
      start = -1
      node_count.times do |index|
        next unless in_degree[index].zero?

        unless start == -1
          raise InvalidArgumentError, "Transform graph is disconnected."
        end
        start = index
      end
      raise InvalidArgumentError, "Transform graph has no start node." if start == -1

      visited = Array.new(node_count, false)
      ordered = []
      current = start
      node_count.times do
        if current.negative? || current >= node_count || visited[current]
          raise InvalidArgumentError, "Transform graph is not a single acyclic path."
        end

        visited[current] = true
        node = @registry[ids[current]]
        if node.nil?
          raise InvalidArgumentError,
                "Decoder registry does not contain transform node id: #{ids[current]}"
        end

        ordered << node
        current = next_indices[current]
      end
      unless current == -1
        raise InvalidArgumentError, "Transform graph does not terminate at one node."
      end

      ordered
    end

    def write_unsigned_short(output, value)
      output.write_byte((value >> 8) & 0xFF)
      output.write_byte(value & 0xFF)
    end

    def read_unsigned_short(input)
      ((input.read_byte & 0xFF) << 8) | (input.read_byte & 0xFF)
    end
  end
end
