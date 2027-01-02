# Changelog

All notable changes to the `zenmanage` Ruby gem are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.4.0] - 2027-01-02

### Added

- `Zenmanage::Cache::RedisCache` keeps the rules in Redis, so processes on several servers share them. Pass it a `url` or
  your app's own `redis` client, and give it to `with_cache` or `config.cache`. It needs the `redis` gem, which you add to
  your `Gemfile` yourself: the SDK still has no runtime dependencies. With a `url`, each wait for Redis stops after 2
  seconds, which `timeout` changes. The cache key is the same as before. (ZEN-1063)

### Changed

- A flag from `all` reports usage the first time its value is read, with the context and default from when `all` was
  called. Before, flags read through `all` were never reported. Calling `all` still reports nothing, and neither does
  `to_h`. Code that reads the value of every flag marks every flag as used, and `render json: flag` reads it. If you
  call `report_usage` after reading a flag from `all`, remove that call, or the flag counts as used twice. (ZEN-1077)
- The cache keeps the rules for 30 days past `cache_ttl`, for an app that restarts while the API is down. If you wrote
  your own cache, `set` now gets that longer time as its `ttl`. The cache key is the same, and 1.3.0 can read the entry
  after a downgrade. (ZEN-2781)
- Updated the development dependency `webmock` (5.1.0 to 6.0.0) and the locked `hashdiff` (1.3.0 to 2.0.1) and
  `rexml` (3.4.8 to 3.5.3). The gem's own dependencies and what you install don't change.

### Fixed

- After `refresh_rules` fails, the next load asks the API. Before, it found the old rules in the cache and used them for
  up to another `cache_ttl`, as if the load had worked. (ZEN-2780)
- An app that restarts while the API is down uses its saved rules, also when they are older than `cache_ttl`. Before, it
  served your defaults. This needs a cache that outlives the process, such as `filesystem`. (ZEN-2781)
- A slow load no longer puts older rules back over newer ones that another process saved in the same cache. (ZEN-2785)
- Old saved rules no longer replace newer ones in memory when the clock was set back and saving the rules failed.
  (ZEN-2792)

## [1.3.0] - 2026-12-20

### Added

- The SDK matches hashed identifiers. A rules file can list the identifiers of its context and segment rules as
  digests instead of raw identifiers, and says so in an `identifier_hash` field. The SDK then hashes the context's
  identifier the same way (SHA-256 of the file's salt, a `:`, and the identifier, as lowercase hex) and compares the
  digests, so `equal`, `notequal`, `in` and `notin` rules on contexts and segments give the same answers as before.
  Percentage rollouts still bucket on the raw identifier. A file without the field is read as it always was. There is
  nothing to configure.
- A file with an `identifier_hash` field this release can't use, such as an unknown algorithm or no salt, makes no
  context or segment rule match, `notequal` and `notin` included, and logs one warning. Attribute rules, rollouts and
  flag values keep working.

### Changed

- The rules are cached under a new key, `zenmanage_rules_v2`, and the cache entry keeps the `identifier_hash` field with
  the flags. Rules cached by an earlier release aren't read, so the first load after the upgrade fetches them again.
  A release that doesn't know about hashed identifiers never reads a file that lists digests.
- Updated the development dependencies `webmock` (4.0.0 to 5.1.0) and `yard` (0.9.46 to 0.9.47), the locked `rexml` (3.4.5 to 3.4.8) and `bigdecimal` (4.1.3 to 4.1.4), and the `ruby/setup-ruby` action (1.346.0 to 1.349.0) that CI and publishing use. The gem's own dependencies and what you install don't change.

### Fixed

- A flag whose value the SDK can't read, such as a string flag whose value is `{"duration": "PT5S"}` or a json flag whose value is a bare scalar, is now treated as
  missing: `single()` serves your default and `all` leaves it out. Before, `single()` served the first value in the
  wrapper (`"PT5S"`) and `all` listed the flag with an empty one. This covers an unreadable base value, an unreadable
  value on the rule that matches, and an unreadable rollout value. The value is checked after the rollout and the rules
  have chosen it, so only a context that is served it is affected. A flag with an unreadable base value still serves a
  readable value from a matching rule or rollout.
- A flag with no value of its own and an active rollout is no longer left out of the rules file. That is the state of a
  flag whose only published value is rolling out, with a `target` of `[]`. A context inside the rollout is now served the
  rollout value, and `all` lists the flag. A context outside the rollout, or with no identifier, gets your default, and
  `all` leaves the flag out. A flag with an empty `target` and no readable rollout is still treated as missing. Rules on
  the flag's own, missing value are not evaluated.
- A flag with a base value and an active rollout that has no value of its own is no longer left out of the rules file, so
  everyone got your default. A rollout with no value of its own is now ignored, rules and all, and the base value is
  served, as in the JavaScript, Java and Kotlin SDKs. A rollout whose value the SDK can't read still makes the flag
  missing for the people it serves.

## [1.2.2] - 2026-12-14

### Fixed

- A flag with no `type`, no `target` or an empty value in the rules is now treated as missing: `single()` serves your
  default, `all` leaves it out, and every other flag still evaluates. A flag with no `target` was served as an empty
  value, and one with no `type` as a boolean. The same applies to a flag whose rollout has no value.
- A rollout percentage outside 0 to 100 no longer makes `single()` and `all` raise `ArgumentError`. Below 0 includes
  nobody, and above 100 includes everyone with an identifier.

## [1.2.1] - 2026-12-13

### Fixed

- A rules load that the API or the CDN answers with 401, 403 or 404 is no longer retried. The SDK made 3 attempts; it
  now makes 1, then keeps the rules it already loaded, or uses your defaults if it has none. 429, 5xx and network
  errors still get 3 attempts.

## [1.2.0] - 2026-12-11

### Fixed

- A stalled API no longer holds the first evaluation for 60 seconds. `Net::HTTP` resent each timed-out request on its
  own, so every attempt took 20 seconds and sent 2 requests. The SDK now sends 1 request for each of its 3 attempts,
  so `single()` returns the default after about 30 seconds.

### Changed

- A usage report waits 5 seconds for the API instead of 10. It never delayed the caller.

- The specs use `SimpleCov.skip` in place of the deprecated `SimpleCov.add_filter`. Tests only, with no change to the gem.

- Development dependency updates: `webmock` 3 to 4, `rubocop-rspec` 3.10.2 to 3.11.0 and `yard` 0.9.45 to 0.9.46, and the `ruby/setup-ruby` GitHub Action. No changes to the public API or runtime behavior.

## [1.1.0] - 2026-12-04

### Changed

- Development dependency updates: `simplecov` 0.22 to 1.2, `rubocop` 1.93.0 and `webmock` 3.42.0. No changes to the public API or runtime behavior.

### Documentation

- The README links to the Ruby quickstart on zenmanage.com, and says that a short script can exit before its usage
  report is sent, with a way to send one it can wait for.

## [1.0.0] - 2026-11-29

First release of the official Zenmanage SDK for Ruby.

### Added

- Local evaluation of boolean, string, number and JSON flags, with typed accessors that never raise on the wrong type.
- Targeting by context, segment and attribute, matching the Zenmanage API's rule evaluation.
- Percentage rollouts, bucketed the same way as the API and the other SDKs.
- Inline defaults and `DefaultsCollection`, used when a flag is missing or the API can't be reached.
- Usage reporting in the background, with the context and default value.
- Memory, filesystem, null and custom cache backends. Rules reload after `cache_ttl`, and a failed reload keeps the
  rules already loaded.
- Rails integration: auto-configuration, `config.zenmanage` options, `feature_enabled?` and `zen_flags` in controllers
  and views, Rack middleware and the `zenmanage:install` generator.
- `Zenmanage::Webhook::Endpoint`, which refreshes the rules when it receives a signed Zenmanage webhook.
- Requests identify themselves as `zenmanage-ruby`, or `zenmanage-rails` under Rails.
- Supports Ruby 3.2 and later. No runtime gem dependencies.
