# frozen_string_literal: true

# examples/simple_flags.rb
#
# Demonstrates basic boolean, string, number, and json flag evaluation without context.
#
# Usage:
#   ZENMANAGE_ENVIRONMENT_TOKEN=srv_... ruby examples/simple_flags.rb

require_relative "../lib/zenmanage"

config = Zenmanage::ConfigBuilder.create
                                 .with_environment_token(ENV.fetch("ZENMANAGE_ENVIRONMENT_TOKEN", "srv_demo_token"))
                                 .with_cache_backend("null") # disable caching for demo
                                 .build

client = Zenmanage::Client.new(config)
flags  = client.flags

# ── Boolean flag ──────────────────────────────────────────────────────────────
flag = flags.single("dark-mode", false)
puts "dark-mode enabled?  → #{flag.enabled?}"
puts "dark-mode as_bool   → #{flag.as_bool}"

# ── String variant flag ───────────────────────────────────────────────────────
layout = flags.single("checkout-layout", "control")
puts "checkout-layout     → #{layout.as_string}"

# ── Number flag ───────────────────────────────────────────────────────────────
max_items = flags.single("max-items", 10)
puts "max-items           → #{max_items.as_number}"

# ── JSON flag ─────────────────────────────────────────────────────────────────
theme_config = flags.single("theme-config", { "mode" => "light" })
puts "theme-config        → #{theme_config.as_json}"

# ── List all flags ────────────────────────────────────────────────────────────
puts "\nAll flags:"
flags.all.each do |f|
  puts "  #{f.key} (#{f.type}): #{f.value}"
end
