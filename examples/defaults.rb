# frozen_string_literal: true

# examples/defaults.rb
#
# Shows how to configure default flag values used when a flag is not found,
# both as inline defaults and via DefaultsCollection.
#
# Usage:
#   ZENMANAGE_ENVIRONMENT_TOKEN=srv_... ruby examples/defaults.rb

require_relative "../lib/zenmanage"

config = Zenmanage::ConfigBuilder.create
                                 .with_environment_token(ENV.fetch("ZENMANAGE_ENVIRONMENT_TOKEN", "srv_demo_token"))
                                 .with_cache_backend("null")
                                 .build

client = Zenmanage::Client.new(config)

# ── Inline defaults ───────────────────────────────────────────────────────────
puts "=== Inline Defaults ==="

# Boolean
flag = client.flags.single("unknown-bool-flag", false)
puts "unknown-bool-flag → #{flag.as_bool}"

# String
flag = client.flags.single("unknown-string-flag", "control")
puts "unknown-string-flag → #{flag.as_string}"

# Number
flag = client.flags.single("unknown-number-flag", 5)
puts "unknown-number-flag → #{flag.as_number}"

# JSON (Hash and Array defaults are both typed as json, not stringified)
flag = client.flags.single("unknown-json-flag", { "mode" => "light" })
puts "unknown-json-flag → #{flag.as_json}"

# ── DefaultsCollection ────────────────────────────────────────────────────────
puts "\n=== DefaultsCollection ==="

defaults = Zenmanage::DefaultsCollection.from_hash(
  "feature-a" => true,
  "feature-b" => "variant-b",
  "feature-c" => 42,
  "feature-d" => { "mode" => "light" },
)

flags = client.flags.with_defaults(defaults)

puts "feature-a → #{flags.single("feature-a").as_bool}"
puts "feature-b → #{flags.single("feature-b").as_string}"
puts "feature-c → #{flags.single("feature-c").as_number}"
puts "feature-d → #{flags.single("feature-d").as_json}"

# ── Raises when no default available ─────────────────────────────────────────
puts "\n=== Error Handling ==="
begin
  client.flags.single("completely-unknown")
rescue Zenmanage::EvaluationError => e
  puts "EvaluationError raised as expected: #{e.message}"
end
