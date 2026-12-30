# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |task|
  task.libs << "lib"
  task.libs << "test"
  task.pattern = "test/**/*_test.rb"
end

desc "Run RuboCop"
task :lint do
  sh "bundle exec rubocop"
end

desc "Build the gem into the current directory"
task :build do
  sh "gem build dcp-ruby.gemspec"
end

task default: %i[test lint]
