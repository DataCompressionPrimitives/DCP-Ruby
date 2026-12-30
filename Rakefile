# frozen_string_literal: true

require "open3"
require "rake/testtask"
require "rbconfig"

Rake::TestTask.new(:test) do |task|
  task.libs << "lib"
  task.libs << "test"
  task.pattern = "test/**/*_test.rb"
end

desc "Check Ruby syntax across library, tests and project files"
task :lint do
  files = Dir["lib/**/*.rb", "test/**/*.rb", "*.gemspec", "Rakefile", "Gemfile"].sort
  files.each do |file|
    output, status = Open3.capture2e(RbConfig.ruby, "-wc", file)
    raise "Syntax check failed for #{file}:\n#{output}" unless status.success? && output.include?("Syntax OK")
  end
  puts "#{files.length} Ruby files syntax OK"
end

desc "Run tests with line and branch coverage (built-in Coverage, no gems)"
task :coverage do
  ENV["COVERAGE"] = "1"
  ENV["COVERAGE_MIN_LINES"] ||= "99.5"
  ENV["COVERAGE_MIN_BRANCHES"] ||= "98.0"
  Rake::Task[:test].invoke
end

desc "Run RuboCop (optional; pending style cleanup)"
task :rubocop do
  sh "bundle exec rubocop"
end

desc "Build the gem into the current directory"
task :build do
  sh "gem build dcp-ruby.gemspec"
end

task default: %i[test lint]
