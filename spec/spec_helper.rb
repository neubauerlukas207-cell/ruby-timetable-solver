# frozen_string_literal: true

require "stringio"
require "tmpdir"
require_relative "../lib/timetable"

Dir[File.join(__dir__, "support", "**", "*.rb")].each { |f| require f }

EXAMPLES_DIR = File.expand_path("../examples", __dir__)

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end
  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end
  config.disable_monkey_patching!
  config.example_status_persistence_file_path = ".rspec_status"
  config.order = :random
  Kernel.srand config.seed

  config.include ProblemFactory
  config.include HardConstraints
end
