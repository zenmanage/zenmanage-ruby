# frozen_string_literal: true

# examples/percentage_rollouts.rb
#
# Shows how percentage-based rollouts work. Users are bucketed deterministically
# using CRC32 so the same user always gets the same experience.
#
# Usage:
#   ZENMANAGE_ENVIRONMENT_TOKEN=srv_... ruby examples/percentage_rollouts.rb

require_relative "../lib/zenmanage"

# Demonstrate the bucketing algorithm directly ────────────────────────────────
salt = "my-feature-salt"

puts "Bucketing 10 users into a 50% rollout:"
10.times do |i|
  id      = "user-#{i}"
  bucket  = Zenmanage::RolloutBucket.in_bucket?(salt, id, 50)
  puts "  #{id.ljust(12)} → #{bucket ? "IN rollout" : "NOT in rollout"}"
end

# Demonstrate with a live client ──────────────────────────────────────────────
config = Zenmanage::ConfigBuilder.create
                                 .with_environment_token(ENV.fetch("ZENMANAGE_ENVIRONMENT_TOKEN", "srv_demo_token"))
                                 .with_cache_backend("null")
                                 .build

client = Zenmanage::Client.new(config)

puts "\nLive flag evaluation across users:"
%w[user-0 user-1 user-2 user-3].each do |uid|
  ctx   = Zenmanage::Context.single("user", uid)
  flags = client.flags.with_context(ctx)
  flag  = flags.single("rollout-feature", false)
  puts "  #{uid.ljust(10)} → #{flag.enabled? ? "ENABLED" : "disabled"}"
end
