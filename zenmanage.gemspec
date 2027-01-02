# frozen_string_literal: true

require_relative "lib/zenmanage/version"

Gem::Specification.new do |spec|
  spec.name          = "zenmanage"
  spec.version       = Zenmanage::VERSION
  spec.authors       = ["Zenmanage"]
  spec.email         = ["hello@zenmanage.com"]

  spec.summary       = "Official Ruby SDK for Zenmanage feature flags"
  spec.description   = <<~DESC
    The official Ruby SDK for the Zenmanage feature flag management platform.
    Provides local flag evaluation, percentage-based rollouts, context-aware
    targeting, flexible caching backends, and seamless Rails integration via
    Railtie and controller helpers.
  DESC
  spec.homepage      = "https://github.com/zenmanage/zenmanage-ruby"
  spec.license       = "MIT"

  spec.required_ruby_version = ">= 3.2"

  spec.files = Dir.glob(%w[
                          lib/**/*.rb
                          examples/**/*.rb
                          README.md
                          LICENSE
                          CHANGELOG.md
                          CODE_OF_CONDUCT.md
                          CONTRIBUTING.md
                          SECURITY.md
                        ])

  spec.require_paths = ["lib"]

  spec.metadata = {
    "bug_tracker_uri" => "https://github.com/zenmanage/zenmanage-ruby/issues",
    "changelog_uri" => "https://github.com/zenmanage/zenmanage-ruby/blob/main/CHANGELOG.md",
    "documentation_uri" => "https://rubydoc.info/gems/zenmanage",
    "homepage_uri" => spec.homepage,
    "allowed_push_host" => "https://rubygems.org",
    "source_code_uri" => "https://github.com/zenmanage/zenmanage-ruby",
    "rubygems_mfa_required" => "true",
  }

  # Runtime dependencies
  # No external runtime dependencies — uses stdlib Net::HTTP for HTTP requests
  # and stdlib Zlib for CRC32 bucketing.

  # Development dependencies. actionpack and railties are only for the Rails
  # integration specs, and redis is for the Redis cache specs; the gem itself doesn't
  # depend on Rails or on redis.
  spec.add_development_dependency "actionpack",   ">= 7.2"
  spec.add_development_dependency "railties",     ">= 7.2"
  spec.add_development_dependency "rake",         "~> 13.0"
  spec.add_development_dependency "redis",        "~> 5.0"
  spec.add_development_dependency "rspec",        "~> 3.0"
  spec.add_development_dependency "rubocop",      "~> 1.0"
  spec.add_development_dependency "rubocop-rspec", "~> 3.10"
  spec.add_development_dependency "simplecov", "~> 1.2"
  spec.add_development_dependency "webmock", "~> 6.0"
  spec.add_development_dependency "yard", "~> 0.9"
end
