# frozen_string_literal: true

require "simplecov"

SimpleCov.start do
  add_filter "/spec/"
  add_filter "/examples/"
  minimum_coverage 90
  enable_coverage :branch
end

require "logger"
require "zenmanage"
require "webmock/rspec"

WebMock.disable_net_connect!

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.filter_run_when_matching :focus
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!
  config.warnings = true
  config.order = :random
  Kernel.srand config.seed

  config.before do
    WebMock.reset!
    @threads_before_example = Thread.list
  end

  # ApiClient#report_usage fires a background thread that most examples never
  # explicitly wait on. Left unjoined, a slow thread from one example can
  # finish mid-way through the *next* example and register its request
  # against that example's freshly-reset WebMock stubs, inflating its request
  # count. Join anything still running before the next example starts so no
  # example's request log can be polluted by a prior example's thread. This is
  # cleanup, not an assertion: swallow whatever the thread raised (e.g. many
  # examples never stub the usage endpoint at all, so WebMock's
  # `NetConnectNotAllowedError` — deliberately an `Exception`, not a
  # `StandardError`, so it can't be masked by application code — is expected
  # and not this example's concern).
  config.after do
    (Thread.list - @threads_before_example).each do |thread|
      thread.join(2)
    rescue Exception # rubocop:disable Lint/RescueException
      nil
    end
  end
end

# Runs the block and deterministically waits for any background thread it
# spawns (e.g. ApiClient#report_usage's fire-and-forget usage report) to
# finish, instead of a fixed `sleep` that can race under CI scheduling.
def wait_for_background_threads
  threads_before = Thread.list
  result = yield
  (Thread.list - threads_before).each { |thread| thread.join(1) }
  result
end

# Helper to build a simple rules fixture hash.
def build_rules_fixture(flags: [])
  {
    "version" => "2024-01-01T00:00:00Z",
    "flags" => flags,
  }
end

# Helper to stub the two-step API + CDN calls.
def stub_rules_api(flags: [], api_url: "https://api.zenmanage.com", cdn_url: "https://cdn.example.com")
  cdn_path = "/flags/test-token/rules.json"

  stub_request(:get, "#{api_url}/v1/flag-json")
    .to_return(
      status: 200,
      body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json,
      headers: { "Content-Type" => "application/json" },
    )

  stub_request(:get, "#{cdn_url}#{cdn_path}")
    .to_return(
      status: 200,
      body: build_rules_fixture(flags: flags).to_json,
      headers: { "Content-Type" => "application/json" },
    )
end

def build_boolean_flag(key:, enabled: true)
  {
    "version" => "1",
    "type" => "boolean",
    "key" => key,
    "name" => key.capitalize,
    "target" => {
      "version" => "1",
      "expiredAt" => nil,
      "publishedAt" => "2024-01-01T00:00:00Z",
      "scheduledAt" => nil,
      "value" => { "version" => "1", "value" => { "boolean" => enabled } },
    },
    "rules" => [],
  }
end

def build_string_flag(key:, value: "control")
  {
    "version" => "1",
    "type" => "string",
    "key" => key,
    "name" => key.capitalize,
    "target" => {
      "version" => "1",
      "expiredAt" => nil,
      "publishedAt" => "2024-01-01T00:00:00Z",
      "scheduledAt" => nil,
      "value" => { "version" => "1", "value" => { "string" => value } },
    },
    "rules" => [],
  }
end

def build_number_flag(key:, value: 42)
  {
    "version" => "1",
    "type" => "number",
    "key" => key,
    "name" => key.capitalize,
    "target" => {
      "version" => "1",
      "expiredAt" => nil,
      "publishedAt" => "2024-01-01T00:00:00Z",
      "scheduledAt" => nil,
      "value" => { "version" => "1", "value" => { "number" => value } },
    },
    "rules" => [],
  }
end

# A json-typed flag (structured object/array value), natively supported
# alongside boolean/string/number.
def build_json_flag(key:, value: { "nested" => "value" })
  {
    "version" => "1",
    "type" => "json",
    "key" => key,
    "name" => key.capitalize,
    "target" => {
      "version" => "1",
      "expiredAt" => nil,
      "publishedAt" => "2024-01-01T00:00:00Z",
      "scheduledAt" => nil,
      "value" => { "version" => "1", "value" => { "json" => value } },
    },
    "rules" => [],
  }
end

# A flag of a type this SDK release doesn't know about yet (a hypothetical
# future "duration" type, not "json" which this SDK now supports natively —
# see the "json flags" examples in flag_manager_spec.rb). Used to confirm
# unknown flag types still degrade safely instead of raising or corrupting
# neighboring flags.
def build_unknown_type_flag(key:, value: "30s")
  {
    "version" => "1",
    "type" => "duration",
    "key" => key,
    "name" => key.capitalize,
    "target" => {
      "version" => "1",
      "expiredAt" => nil,
      "publishedAt" => "2024-01-01T00:00:00Z",
      "scheduledAt" => nil,
      "value" => { "version" => "1", "value" => { "duration" => value } },
    },
    "rules" => [],
  }
end
