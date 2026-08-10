# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rubocop/rake_task"

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

desc "Run RuboCop with auto-fix"
RuboCop::RakeTask.new(:rubocop_fix) do |t|
  t.options = ["--autocorrect"]
end

task default: %i[spec rubocop]
