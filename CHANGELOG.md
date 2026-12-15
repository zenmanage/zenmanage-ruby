# Changelog

All notable changes to the `zenmanage` Ruby gem are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.2.2] - 2026-12-14

### Fixed

- A flag with no `type`, no `target` or an empty value in the rules is now treated as missing: `single()` serves your default, `all`
  leaves it out, and every other flag still evaluates. A flag with no `target` was served as an empty value, and one
  with no `type` as a boolean. The same applies to a flag whose rollout has no value.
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
