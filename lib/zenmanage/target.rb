# frozen_string_literal: true

module Zenmanage
  # Represents a flag target — the default value shown when no rule matches.
  # @api private
  class Target
    attr_reader :version, :expired_at, :published_at, :scheduled_at, :value

    def initialize(value:, version: "", expired_at: nil, published_at: nil, scheduled_at: nil)
      @version      = version.to_s
      @expired_at   = expired_at
      @published_at = published_at
      @scheduled_at = scheduled_at
      @value        = value
    end

    # Whether a target payload has a value to serve. The API sends `[]` as the target
    # of a flag with no published value.
    #
    # @return [Boolean]
    def self.value?(data)
      wrapper = data.is_a?(Hash) && HashAccess.value(data, :value)
      return false unless wrapper.is_a?(Hash)

      # `false` is a value, so this can't go through HashAccess.
      !wrapper.fetch("value") { wrapper[:value] }.nil?
    end

    def self.from_hash(data)
      new(
        version: HashAccess.string(data, :version, ""),
        expired_at: HashAccess.value(data, :expired_at),
        published_at: HashAccess.value(data, :published_at),
        scheduled_at: HashAccess.value(data, :scheduled_at),
        value: RuleValue.from_hash(HashAccess.hash(data, :value)),
      )
    end

    def to_h
      {
        "version" => @version,
        "expired_at" => @expired_at,
        "published_at" => @published_at,
        "scheduled_at" => @scheduled_at,
        "value" => @value.to_h,
      }
    end
  end
end
