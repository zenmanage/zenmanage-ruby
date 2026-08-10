# frozen_string_literal: true

module Zenmanage
  # Represents a flag target — the default value shown when no rule matches.
  # @api private
  class Target
    attr_reader :version, :expired_at, :published_at, :scheduled_at, :value

    def initialize(version: "", expired_at: nil, published_at: nil, scheduled_at: nil, value:)
      @version      = version.to_s
      @expired_at   = expired_at
      @published_at = published_at
      @scheduled_at = scheduled_at
      @value        = value
    end

    def self.from_hash(data)
      new(
        version:      (data["version"] || data[:version] || "").to_s,
        expired_at:   data["expired_at"]   || data[:expired_at],
        published_at: data["published_at"] || data[:published_at],
        scheduled_at: data["scheduled_at"] || data[:scheduled_at],
        value:        RuleValue.from_hash(data["value"] || data[:value] || {})
      )
    end

    def to_h
      {
        "version"      => @version,
        "expired_at"   => @expired_at,
        "published_at" => @published_at,
        "scheduled_at" => @scheduled_at,
        "value"        => @value.to_h
      }
    end
  end
end
