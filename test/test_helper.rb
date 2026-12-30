# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require_relative "support/coverage" if ENV["COVERAGE"] == "1"
require "minitest/autorun"
require "dcp"
