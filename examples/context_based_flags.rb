# frozen_string_literal: true

# examples/context_based_flags.rb
#
# Demonstrates how to pass user and organization context so that targeting
# rules in Zenmanage can evaluate against them.
#
# Usage:
#   ZENMANAGE_ENVIRONMENT_TOKEN=srv_... ruby examples/context_based_flags.rb

require_relative '../lib/zenmanage'

config = Zenmanage::ConfigBuilder.create
                                 .with_environment_token(ENV.fetch('ZENMANAGE_ENVIRONMENT_TOKEN', 'srv_demo_token'))
                                 .with_cache_backend('null')
                                 .build

client = Zenmanage::Client.new(config)

# ── Simple user context ───────────────────────────────────────────────────────
user_ctx = Zenmanage::Context.single('user', 'user-42', name: 'Alice')

user_flags = client.flags.with_context(user_ctx)
puts "dark-mode for Alice → #{user_flags.single('dark-mode', false).enabled?}"

# ── Context with attributes ───────────────────────────────────────────────────
pro_user = Zenmanage::Context.new('user', identifier: 'user-99', name: 'Bob')
pro_user.add_attribute(Zenmanage::Attribute.new('plan',   ['pro']))
pro_user.add_attribute(Zenmanage::Attribute.new('locale', ['en-GB']))

pro_flags = client.flags.with_context(pro_user)
puts "checkout-layout for pro Bob → #{pro_flags.single('checkout-layout', 'control').as_string}"

# ── Organisation context ──────────────────────────────────────────────────────
org_ctx = Zenmanage::Context.from_hash(
  'type' => 'org',
  'identifier' => 'org-123',
  'name' => 'Acme Corp',
  'attributes' => [
    { 'key' => 'tier', 'values' => ['enterprise'] },
  ],
)

org_flags = client.flags.with_context(org_ctx)
puts "feature for Acme Corp → #{org_flags.single('enterprise-dashboard', false).enabled?}"
