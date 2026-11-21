# Changelog

All notable changes to the `zenmanage` Ruby gem are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

## [1.1.0] - 2026-11-21

### Added

- `Flag#as_json` — the SDK now supports the `json` flag type, exposing structured (Hash/Array)
  flag values alongside the existing `as_bool`/`as_string`/`as_number` accessors. `Hash`/`Array`
  default values passed to `single` or `DefaultsCollection` are now typed as `json` (previously
  stringified). See the README's "Value Types & Cross-Type Coercion" section for the full
  coercion reference.

### Changed

- Pinned GitHub Actions to commit SHAs and enabled Dependabot updates for them. No SDK behavior changes.
- Renamed SDK request headers to use a consistent `X-ZEN-` prefix, matching the server-side convention:
  - `X-API-Key` → `X-ZEN-API-KEY`
  - `X-ZENMANAGE-CONTEXT` → `X-ZEN-CONTEXT`
  - `X-Default-Value` → `X-ZEN-DEFAULT-VALUE`
  - The API still accepts the old header names as legacy aliases, so this is non-breaking.

- The gemspec now declares `required_ruby_version >= 3.0`, which it previously left unset.
- Updated the development dependencies `rubocop-rspec` (2 to 3), `rubocop`, `webmock` and `yard`. No changes to the gem's runtime dependencies.

### Fixed

- `ApiClient#report_usage`'s background retry no longer treats every `StandardError` as
  retryable. Only actual transient/connection errors (timeouts, connection resets, DNS/SSL
  failures, etc.) trigger a retry now; any other error is logged once and the report is not
  retried, eliminating a source of duplicate usage-report requests.
- `Flag.from_hash` now rejects flags of a type this SDK release doesn't know how to
  evaluate instead of silently parsing them. An unrecognized flag is dropped
  (and logged once) the same way a flag with malformed rules already was, so lookups for
  it fall back to the caller's default — same as a missing flag — instead of returning a
  mis-coerced version of the raw value. Every other flag in the same payload is unaffected.
- `FlagManager#single` now reports the default value on every usage report. Previously the
  default was only sent when the flag was missing and the SDK fell back to it, so flags that
  resolved normally were reported without the value the caller would have used. This matches
  the JavaScript SDK's behaviour.
- `FlagManager#single` (and `#all`) now fall back to the caller's provided default instead of
  raising when the environment is totally unreachable (e.g. an invalid environment key causing
  an HTTP 401, or a network failure). Previously a rules-fetch failure propagated as an
  exception even when a usable default was available. This matches the reference PHP SDK's
  `loadFlagsOrFallBackToDefaults()` pattern.
- `Zenmanage.configure` raised `NameError: uninitialized constant OpenStruct` on any Ruby
  where `ostruct` wasn't already loaded elsewhere, since the gem never required it directly.
- `FilesystemCache#delete` no longer checks `File.exist?` before deleting, closing a race
  where a concurrently removed entry would raise `Errno::ENOENT` out of the cache.

### Internal

- Fixed the RuboCop configuration (it never set `Style/StringLiterals` to `double_quotes`,
  against the codebase's actual style) and cleared all 2,368 resulting lint offenses, so
  CI's lint step can pass. No public API changed.
- Extracted `Zenmanage::HashAccess` for the String-or-Symbol key reads every `.from_hash`
  performs, and simplified the deserializers and rule evaluation around it.
- Added a `.gitignore` and untracked the build artifacts the repo had been versioning
  (`vendor/bundle/`, `coverage/`, `.rspec_status`). The published gem is unaffected —
  the gemspec builds `spec.files` from an explicit glob.
- Replaced the `sleep(0.05)`-based synchronization in the usage-report specs with a
  deterministic wait for the background thread `ApiClient#report_usage` spawns (join the
  thread directly in `api_client_spec.rb`, or via a `wait_for_background_threads` spec
  helper where the thread reference isn't exposed), removing a source of CI flakiness.
- Added a suite-wide `spec_helper.rb` teardown that joins any usage-report thread still
  running after an example finishes. Almost every `FlagManager#single` example spawns one
  of these (usage reporting defaults to on), and most never waited on it; an unjoined
  thread could finish mid-way through the *next* example and register its request against
  that example's freshly-reset WebMock stubs, which is what actually produced the
  double-counted request in ZEN-1745 rather than a genuine mid-request retry.

## [1.0.0] — 2024-01-01

### Added

- Initial release of the official Zenmanage Ruby SDK.
- `Zenmanage::Client` — main entry point.
- `Zenmanage::ConfigBuilder` — fluent builder with environment-variable support.
- `Zenmanage::FlagManager` — flag fetching, caching, and evaluation.
- `Zenmanage::RuleEngine` — local rule evaluation supporting `equal`, `in`, `gt`,
  `gte`, `lt`, `lte`, `isnull`, `contains`, `startswith`, `endswith`, `regex`
  comparers with negation (`not_` prefix).
- `Zenmanage::RolloutBucket` — CRC32-based percentage bucketing compatible with
  the PHP and JavaScript SDKs.
- `Zenmanage::Context` and `Zenmanage::Attribute` — context and attribute models.
- `Zenmanage::DefaultsCollection` — fallback default values.
- Cache backends: `memory` (thread-safe, default), `filesystem` (persisted JSON),
  `null` (no-op).
- Rails integration via `Zenmanage::Rails::Railtie`, `Middleware`, and
  `ControllerHelpers` (`zen_flags` / `feature_enabled?` helpers).
- No runtime gem dependencies — uses stdlib `Net::HTTP` and `Zlib`.
