# frozen_string_literal: true

require "zlib"

module Zenmanage
  # Percentage rollout bucketing algorithm.
  #
  # Uses CRC32 (IEEE polynomial) to deterministically assign context identifiers
  # to buckets. The algorithm matches PHP's `hash("crc32b", ...)` and the
  # JavaScript SDK's CRC32B implementation, ensuring consistent bucketing
  # across all SDKs and the API.
  #
  # @example
  #   Zenmanage::RolloutBucket.in_bucket?("my-salt", "user-123", 50)
  #   # => true or false, deterministically
  class RolloutBucket
    # Determine whether a context identifier falls within a rollout bucket.
    #
    # The algorithm is deterministic: the same `(salt, identifier)` pair always
    # produces the same result. Increasing the percentage only adds new contexts
    # to the bucket — it never removes existing ones (monotonic expansion).
    #
    # @param salt [String] random string unique to the rollout, used as hash seed
    # @param identifier [String, nil] context identifier (e.g., user ID).
    #   Returns `false` when `nil` or empty.
    # @param percentage [Integer] rollout percentage. Below 0 counts as 0 and above 100
    #   as 100: buckets run from 0 to 99, so neither needs a special case.
    # @return [Boolean]
    def self.in_bucket?(salt, identifier, percentage)
      return false if identifier.nil? || identifier.to_s.empty?

      input  = "#{salt}:#{identifier}"
      hash   = Zlib.crc32(input) & 0xFFFFFFFF # ensure unsigned 32-bit
      bucket = hash % 100

      bucket < percentage
    end
  end
end
