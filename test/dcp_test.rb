# frozen_string_literal: true

require_relative "test_helper"

class DcpTest < Minitest::Test
  def test_version_is_semver
    assert_match(/\A\d+\.\d+\.\d+\z/, DCP::VERSION)
  end

  def test_version_matches_gemspec
    spec = Gem::Specification.load(File.expand_path("../dcp-ruby.gemspec", __dir__))
    assert_equal DCP::VERSION, spec.version.to_s
  end
end
