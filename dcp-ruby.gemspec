# frozen_string_literal: true

require_relative "lib/dcp/version"

Gem::Specification.new do |spec|
  spec.name = "dcp-ruby"
  spec.version = DCP::VERSION
  spec.authors = ["DataCompressionPrimitives"]
  spec.summary = "Data Compression Primitives for Ruby"
  spec.description = "Streaming bit I/O, variable-length integers, compression codecs and " \
                     "domain primitives for Data Compression Primitives (DCP) in Ruby."
  spec.homepage = "https://github.com/DataCompressionPrimitives/DCP-Ruby"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*.rb", "README.md", "LICENSE.md", "CHANGELOG.md"]
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "base64"

  spec.metadata = {
    "homepage_uri" => "https://datacompressionprimitives.github.io/",
    "source_code_uri" => "https://github.com/DataCompressionPrimitives/DCP-Ruby",
    "changelog_uri" => "https://github.com/DataCompressionPrimitives/DCP-Ruby/blob/main/CHANGELOG.md",
    "documentation_uri" => "https://github.com/DataCompressionPrimitives/DCP-Ruby#readme"
  }
end
