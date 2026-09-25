# Zenmanage Ruby SDK

[![Gem Version](https://badge.fury.io/rb/zenmanage.svg)](https://badge.fury.io/rb/zenmanage)
[![CI](https://github.com/zenmanage/zenmanage-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/zenmanage/zenmanage-ruby/actions)
[![Coverage](https://img.shields.io/badge/coverage-90%25%2B-brightgreen)](https://github.com/zenmanage/zenmanage-ruby)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

The official Ruby SDK for [Zenmanage](https://zenmanage.com) feature flag management.

---

## Features

- **Local evaluation** — rules are fetched once and cached; every flag evaluation is in-process
- **Context-aware targeting** — scope flags to users, organisations, or any custom context with attributes
- **Percentage rollouts** — deterministic CRC32-based bucketing for consistent user experiences
- **Flexible caching** — memory (default), filesystem (shared across workers), or null (no cache)
- **Rails integration** — automatic Railtie, per-request middleware, and controller helpers
- **No runtime dependencies** — uses Ruby's built-in `Net::HTTP` and `Zlib`

---

## Installation

Add to your `Gemfile`:

```ruby
gem "zenmanage"
```

Then:

```bash
bundle install
```

Or install directly:

```bash
gem install zenmanage
```

---

## Quick Start

```ruby
require "zenmanage"

config = Zenmanage::ConfigBuilder.create
  .with_environment_token(ENV["ZENMANAGE_ENVIRONMENT_TOKEN"])
  .build

client = Zenmanage::Client.new(config)

# Boolean flag
if client.flags.single("dark-mode").enabled?
  puts "Dark mode is on"
end

# String variant
layout = client.flags.single("checkout-layout", "control").as_string

# Number flag
limit = client.flags.single("max-items", 10).as_number

# JSON flag (structured object/array values)
config = client.flags.single("theme-config", { "mode" => "light" }).as_json
```

---

## Configuration

### Via builder

```ruby
config = Zenmanage::ConfigBuilder.create
  .with_environment_token("srv_your_token")  # required — must start with srv_
  .with_cache_ttl(3600)                      # seconds; default 3600
  .with_cache_backend("memory")              # "memory" | "filesystem" | "null"
  .with_cache_directory("/tmp/zen_cache")    # required for "filesystem" backend
  .with_usage_reporting(true)                # default true
  .with_api_endpoint("https://api.zenmanage.com")
  .with_logger(Rails.logger)
  .build
```

### Via environment variables

```bash
export ZENMANAGE_ENVIRONMENT_TOKEN=srv_your_token
export ZENMANAGE_CACHE_TTL=3600
export ZENMANAGE_CACHE_BACKEND=memory
export ZENMANAGE_CACHE_DIR=/tmp/zen_cache
export ZENMANAGE_ENABLE_USAGE_REPORTING=true
export ZENMANAGE_API_ENDPOINT=https://api.zenmanage.com
```

```ruby
config = Zenmanage::ConfigBuilder.from_environment.build
client = Zenmanage::Client.new(config)
```

---

## Flag Evaluation

### Boolean flags

```ruby
flags = client.flags

if flags.single("new-feature").enabled?
  # feature is on
end

flags.single("dark-mode").as_bool     # => true / false
```

### String variant flags

```ruby
variant = flags.single("checkout-layout", "control").as_string
# => "control" | "variant-a" | "variant-b"
```

### Number flags

```ruby
limit = flags.single("max-results", 20).as_number
# => 20.0
```

### JSON flags

```ruby
# Structured configuration values (both JSON objects and JSON arrays
# decode to their natural Ruby shape -- a Hash or an Array)
theme = flags.single("theme-config", { "mode" => "light", "accent" => "#4f46e5" }).as_json

rollout_plan = flags.single("rollout-plan", []).as_json
```

### Listing all flags

```ruby
client.flags.all.each do |flag|
  puts "#{flag.key}: #{flag.value}"
end
```

---

## Context & Targeting

```ruby
# Simple user context
ctx = Zenmanage::Context.single("user", current_user.id.to_s, name: current_user.name)

flags = client.flags.with_context(ctx)
flags.single("beta-feature").enabled?

# Context with attributes (for rule-based targeting)
ctx = Zenmanage::Context.new("user", identifier: current_user.id.to_s)
ctx.add_attribute(Zenmanage::Attribute.new("plan",   [current_user.plan]))
ctx.add_attribute(Zenmanage::Attribute.new("locale", [I18n.locale.to_s]))

flags = client.flags.with_context(ctx)

# Organisation context
org_ctx = Zenmanage::Context.from_hash(
  "type"       => "org",
  "identifier" => current_org.id.to_s,
  "name"       => current_org.name,
  "attributes" => [
    { "key" => "tier", "values" => [current_org.tier] }
  ]
)

org_flags = client.flags.with_context(org_ctx)
```

---

## Percentage Rollouts

Rollouts are configured in the Zenmanage dashboard. The SDK buckets users
deterministically using CRC32 so the same user always gets the same result:

```ruby
user_ctx = Zenmanage::Context.single("user", "user-42")
flags    = client.flags.with_context(user_ctx)

if flags.single("new-checkout").enabled?
  # user-42 is in the rollout percentage
end
```

You can also use the bucketing algorithm directly:

```ruby
Zenmanage::RolloutBucket.in_bucket?("my-salt", "user-42", 50) # => true or false
```

---

## Default Values

### Inline defaults

```ruby
flags.single("missing-flag", false)          # boolean default
flags.single("missing-flag", "control")      # string default
flags.single("missing-flag", 10)             # number default
flags.single("missing-flag", { "a" => 1 })   # json default (also accepts an Array)
```

### DefaultsCollection

```ruby
defaults = Zenmanage::DefaultsCollection.from_hash(
  "feature-a" => true,
  "variant"   => "control",
  "limit"     => 20
)

scoped_flags = client.flags.with_defaults(defaults)
scoped_flags.single("feature-a").enabled?  # falls back to true if not in API
```

A default's Ruby class determines the type of the synthesized flag: `Hash`/`Array` values are
typed `json` (and exposed via `as_json`), not stringified.

---

## Value Types & Cross-Type Coercion

A flag's `type` is one of `boolean`, `string`, `number`, or `json`. Each type has a matching
accessor (`as_bool`, `as_string`, `as_number`, `as_json`), plus `enabled?` for boolean flags
specifically.

**`as_json`** returns the decoded value as a Ruby `Hash` or `Array` — a JSON object decodes to a
`Hash`, a JSON array to an `Array` — matching how the rest of the SDK already parses API
responses.

**Calling the "wrong" accessor for a flag's type never raises.** Each accessor only recognizes
its own value wrapper (`{"boolean" => ...}`, `{"string" => ...}`, `{"number" => ...}`,
`{"json" => ...}`) and falls back to a safe zero value for every other type — it never attempts a
lossy conversion between types:

| Called on →<br>Flag type ↓ | `as_bool` | `as_string` | `as_number` | `as_json` |
|---|---|---|---|---|
| `boolean` | the bool | `""` | `0` | `{}` |
| `string` | `true` | the string | `0` | `{}` |
| `number` | `true` | `""` | the number | `{}` |
| `json` | `true` | `""` | `0` | the decoded value |

**`as_bool` returns `true` for a `json` flag regardless of the underlying value** (including an
empty `{}` or `[]`) — use `enabled?`, not `as_bool`, when you specifically mean "is this boolean
flag on"; `enabled?` returns `false` outright for any non-boolean flag instead. A `json` flag
whose decoded value isn't itself a `Hash`/`Array` (a bare JSON scalar such as `5` or `"x"`, which
the API allows but which real flags won't normally use) makes `as_json` return `{}` too — the
same safe-zero-value behavior as calling it on a non-json flag, rather than wrapping the scalar
or raising.

**Default values** passed to `single(key, default)` or `DefaultsCollection` are typed from the
Ruby value's own class: a `Hash` or `Array` default becomes a `json`-typed flag (not a stringified
fallback), so `as_json` on a missing flag with a `Hash`/`Array` default returns that value
unchanged.

---

## Rails Integration

The SDK ships with a Railtie that wires everything up automatically.

### Setup

Set the environment variable (or configure in an initialiser):

```bash
export ZENMANAGE_ENVIRONMENT_TOKEN=srv_your_token
```

Or explicitly in `config/initializers/zenmanage.rb`:

```ruby
Zenmanage.configure do |c|
  c.environment_token = Rails.application.credentials.zenmanage_token
  c.cache_ttl         = 900
end
```

### Controller helpers

`zen_flags` and `feature_enabled?` are automatically available in all controllers
and views:

```ruby
class ProductsController < ApplicationController
  def show
    # Boolean check
    @new_layout = feature_enabled?("new-layout")

    # String variant
    @checkout  = zen_flags.single("checkout-flow", "default").as_string

    # With explicit context
    ctx   = Zenmanage::Context.single("user", current_user.id.to_s)
    flags = zen_flags.with_context(ctx)
    @max  = flags.single("max-items", 10).as_number
  end
end
```

In views:

```erb
<% if feature_enabled?("promo-banner") %>
  <%= render "shared/promo_banner" %>
<% end %>
```

---

## Caching

### Memory (default)

```ruby
config = Zenmanage::ConfigBuilder.create
  .with_environment_token("srv_token")
  .with_cache_backend("memory")
  .with_cache_ttl(3600)
  .build
```

Thread-safe and suitable for most single-process deployments. Cached data is
lost when the process restarts.

### Filesystem

```ruby
config = Zenmanage::ConfigBuilder.create
  .with_environment_token("srv_token")
  .with_cache_backend("filesystem")
  .with_cache_directory("/tmp/zenmanage_cache")
  .with_cache_ttl(3600)
  .build
```

Persists across restarts and can be shared between Puma workers running in
separate processes.

### Null

```ruby
config = Zenmanage::ConfigBuilder.create
  .with_environment_token("srv_token")
  .with_cache_backend("null")
  .build
```

Fetches fresh rules on every call. Useful in tests or CI.

---

## Error Handling

```ruby
begin
  client.flags.single("unknown-flag")
rescue Zenmanage::EvaluationError => e
  # Flag not found and no default provided
  puts e.message
rescue Zenmanage::FetchRulesError => e
  # Network / API error after retries
  puts "Could not fetch rules: #{e.message}"
rescue Zenmanage::ConfigurationError => e
  # Invalid SDK configuration
  puts "Configuration error: #{e.message}"
end
```

---

## Development

```bash
git clone https://github.com/zenmanage/zenmanage-ruby
cd zenmanage-ruby
bundle install

# Run tests
bundle exec rspec

# Run tests with coverage
bundle exec rspec --format documentation

# Lint
bundle exec rubocop

# Generate docs
bundle exec yard doc
```

---

## Contributing

Bug reports and pull requests are welcome on GitHub at
<https://github.com/zenmanage/zenmanage-ruby>. Please read
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) before contributing.

---

## License

The gem is available as open source under the terms of the
[MIT License](https://opensource.org/licenses/MIT).
