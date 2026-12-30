# frozen_string_literal: true

module DCP
  class Error < StandardError; end
  class InvalidArgumentError < Error; end
  class IndexOutOfBoundsError < Error; end
  class InvalidStateError < Error; end
end
