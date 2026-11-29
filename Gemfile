# frozen_string_literal: true

source "https://rubygems.org"

gemspec

# Transitive dependency of rubocop. Pinned below 2.0 because 2.x requires
# Ruby >= 3.3, which breaks the Ruby 3.2 job in CI.
gem "parallel", "< 2.0"

# Transitive dependency of rdoc (through railties). Pinned below 4.1 because 4.1+
# requires Ruby >= 3.3, which breaks the Ruby 3.2 job in CI.
gem "rbs", "< 4.1"
