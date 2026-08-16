# frozen_string_literal: true

module Zenmanage
  # Represents a percentage rollout configuration attached to a flag.
  #
  # Present only when a rollout is active. Contains a separate target/rules pair
  # and the bucketing parameters (salt, percentage).
  # @api private
  class Rollout
    attr_reader :target, :rules, :percentage, :salt, :status

    # @param target [Target]
    # @param rules [Array<Rule>]
    # @param percentage [Integer] 0–100
    # @param salt [String]
    # @param status [String] always `"active"` when present
    def initialize(target:, rules:, percentage:, salt:, status: "active")
      @target     = target
      @rules      = Array(rules)
      @percentage = percentage.to_i
      @salt       = salt.to_s
      @status     = status.to_s
    end

    def self.from_hash(data)
      new(
        target: Target.from_hash(HashAccess.hash(data, :target)),
        rules: HashAccess.array(data, :rules).map { |r| Rule.from_hash(r) },
        percentage: HashAccess.integer(data, :percentage),
        salt: HashAccess.string(data, :salt, ""),
        status: HashAccess.string(data, :status, "active"),
      )
    end

    def to_h
      {
        "target" => @target.to_h,
        "rules" => @rules.map(&:to_h),
        "percentage" => @percentage,
        "salt" => @salt,
        "status" => @status,
      }
    end
  end
end
