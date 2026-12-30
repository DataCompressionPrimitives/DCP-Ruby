# frozen_string_literal: true

module DCP
  module Examples
    module Support
      RESOURCES = File.expand_path("resources", __dir__)

      module_function

      def fixture_path(relative)
        File.join(RESOURCES, relative)
      end

      def read_fixture(relative)
        File.binread(fixture_path(relative))
      end
    end
  end
end
