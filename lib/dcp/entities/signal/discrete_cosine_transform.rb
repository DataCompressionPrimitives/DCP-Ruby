# frozen_string_literal: true

require_relative "../../errors"

module DCP
  module DiscreteCosineTransform
    module_function

    def forward(input)
      raise InvalidArgumentError, "Input must not be null." if input.nil?

      size = input.length
      output = Array.new(size, 0.0)
      return output if size.zero?

      zero_scale = Math.sqrt(1.0 / size)
      scale = Math.sqrt(2.0 / size)
      size.times do |k|
        sum = 0.0
        size.times do |n|
          sum += input[n].to_f * Math.cos((Math::PI * (n + 0.5) * k) / size)
        end
        output[k] = sum * (k.zero? ? zero_scale : scale)
      end
      output
    end

    def inverse(coefficients)
      raise InvalidArgumentError, "Coefficients must not be null." if coefficients.nil?

      size = coefficients.length
      output = Array.new(size, 0.0)
      return output if size.zero?

      zero_scale = Math.sqrt(1.0 / size)
      scale = Math.sqrt(2.0 / size)
      size.times do |n|
        sum = coefficients[0].to_f * zero_scale
        (1...size).each do |k|
          sum += coefficients[k].to_f * scale * Math.cos((Math::PI * (n + 0.5) * k) / size)
        end
        output[n] = sum
      end
      output
    end

    def forward_2d(block, size)
      validate_block(block, size)
      temp = Array.new(block.length, 0.0)
      size.times do |y|
        row = block[y * size, size].map(&:to_f)
        transformed_row = forward(row)
        size.times { |x| temp[y * size + x] = transformed_row[x] }
      end
      result = Array.new(block.length, 0.0)
      size.times do |x|
        column = Array.new(size) { |y| temp[y * size + x] }
        transformed_column = forward(column)
        size.times { |y| result[y * size + x] = transformed_column[y] }
      end
      result
    end

    def inverse_2d(coefficients, size)
      validate_block(coefficients, size)
      temp = Array.new(coefficients.length, 0.0)
      size.times do |y|
        row = coefficients[y * size, size].map(&:to_f)
        inverse_row = inverse(row)
        size.times { |x| temp[y * size + x] = inverse_row[x] }
      end
      result = Array.new(coefficients.length, 0.0)
      size.times do |x|
        column = Array.new(size) { |y| temp[y * size + x] }
        inverse_column = inverse(column)
        size.times { |y| result[y * size + x] = inverse_column[y] }
      end
      result
    end

    def validate_block(block, size)
      raise InvalidArgumentError, "Invalid DCT block dimensions." if block.nil? || size < 1 || block.length != size * size
    end
    private_class_method :validate_block
  end
end
