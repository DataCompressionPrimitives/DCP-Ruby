# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module Quadtree
    class Block
      attr_reader :x, :y, :size

      def initialize(x, y, size)
        @x = x
        @y = y
        @size = size
        freeze
      end

      def ==(other)
        other.is_a?(Block) && @x == other.x && @y == other.y && @size == other.size
      end
      alias eql? ==

      def hash
        [@x, @y, @size].hash
      end

      def inspect
        "#<DCP::Quadtree::Block x=#{@x} y=#{@y} size=#{@size}>"
      end
    end

    module_function

    def partition(width, height, minimum_block_size, maximum_block_size, split_predicate = nil, &block)
      if width <= 0 || height <= 0 || minimum_block_size < 1 || maximum_block_size < minimum_block_size
        raise InvalidArgumentError, "Invalid quadtree dimensions."
      end
      unless power_of_two?(minimum_block_size) && power_of_two?(maximum_block_size)
        raise InvalidArgumentError, "Quadtree block sizes must be powers of two."
      end
      if (width % maximum_block_size) != 0 || (height % maximum_block_size) != 0 ||
         (maximum_block_size % minimum_block_size) != 0
        raise InvalidArgumentError, "Quadtree image dimensions must align to block sizes."
      end

      predicate = split_predicate || block
      raise InvalidArgumentError, "Split predicate must not be null." if predicate.nil?
      raise InvalidArgumentError, "Split predicate must be callable." unless predicate.respond_to?(:call)

      blocks = []
      y = 0
      while y < height
        x = 0
        while x < width
          split(Block.new(x, y, maximum_block_size), minimum_block_size, predicate, blocks)
          x += maximum_block_size
        end
        y += maximum_block_size
      end
      blocks
    end

    def split(block, minimum_block_size, predicate, blocks)
      if block.size > minimum_block_size && predicate.call(block)
        half = block.size / 2
        split(Block.new(block.x, block.y, half), minimum_block_size, predicate, blocks)
        split(Block.new(block.x + half, block.y, half), minimum_block_size, predicate, blocks)
        split(Block.new(block.x, block.y + half, half), minimum_block_size, predicate, blocks)
        split(Block.new(block.x + half, block.y + half, half), minimum_block_size, predicate, blocks)
      else
        blocks << block
      end
    end
    private_class_method :split

    def power_of_two?(value)
      value.positive? && (value & (value - 1)).zero?
    end
    private_class_method :power_of_two?
  end
end
