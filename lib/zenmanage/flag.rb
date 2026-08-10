# frozen_string_literal: true

module Zenmanage
  # Represents a feature flag with its metadata, rules, and evaluated target value.
  #
  # Instances are returned by {FlagManager#single} and {FlagManager#all}.
  #
  # @example Boolean flag
  #   flag = client.flags.single("dark-mode")
  #   if flag.enabled?
  #     # render dark mode
  #   end
  #
  # @example String flag
  #   variant = client.flags.single("checkout-layout").as_string
  #
  # @example Number flag
  #   limit = client.flags.single("rate-limit").as_number
  class Flag
    attr_reader :version, :type, :key, :name, :target, :rules, :rollout

    # @param version [String]
    # @param type [String] `"boolean"`, `"string"`, or `"number"`
    # @param key [String] unique flag identifier
    # @param name [String] human-readable flag name
    # @param target [Target] the evaluated target value
    # @param rules [Array<Rule>]
    # @param rollout [Rollout, nil]
    def initialize(version:, type:, key:, name:, target:, rules: [], rollout: nil)
      @version = version.to_s
      @type    = type.to_s
      @key     = key.to_s
      @name    = name.to_s
      @target  = target
      @rules   = Array(rules)
      @rollout = rollout
    end

    # Returns `true` when the flag's value is truthy.
    #
    # For boolean flags, returns the boolean value.
    # For string flags, returns true if non-empty.
    # For number flags, returns true if non-zero.
    #
    # @return [Boolean]
    def enabled?
      as_bool
    end

    # Coerce the flag value to a boolean.
    #
    # @return [Boolean]
    def as_bool
      raw = @target.value.value
      if raw.is_a?(Hash)
        val = raw["boolean"]
        return !!val unless val.nil?

        # For string values, return false if empty, true if non-empty
        if raw.key?("string")
          return !raw["string"].to_s.empty?
        end

        # For number values, return false if zero, true if non-zero
        if raw.key?("number")
          num = raw["number"]
          return num.is_a?(Numeric) ? !num.zero? : !num.to_s.to_f.zero?
        end

        # Fallback: check first non-nil value
        first_val = raw.values.first
        if first_val.is_a?(String)
          return !first_val.empty?
        elsif first_val.is_a?(Numeric)
          return !first_val.zero?
        end
        return !!first_val
      end

      # For non-hash values
      if raw.is_a?(String)
        return !raw.empty?
      elsif raw.is_a?(Numeric)
        return !raw.zero?
      end
      !!raw
    end

    # Coerce the flag value to a String.
    #
    # @return [String]
    def as_string
      raw = @target.value.value
      if raw.is_a?(Hash)
        val = raw["string"] || raw["boolean"]&.to_s || raw["number"]&.to_s
        return val.to_s unless val.nil?

        return raw.values.first.to_s
      end
      raw.to_s
    end

    # Coerce the flag value to a Numeric (Integer or Float).
    #
    # @return [Numeric]
    def as_number
      raw = @target.value.value
      if raw.is_a?(Hash)
        val = raw["number"]
        return val.is_a?(Numeric) ? val : val.to_s.to_r.to_f unless val.nil?

        val = raw["string"]
        return val.to_s.to_f unless val.nil?

        return raw["boolean"] ? 1 : 0 unless raw["boolean"].nil?

        first = raw.values.first
        return first.is_a?(Numeric) ? first : first.to_s.to_f
      end
      raw.is_a?(Numeric) ? raw : raw.to_s.to_f
    end

    # Return the raw flag value.
    #
    # @return [Object]
    def value
      raw = @target.value.value
      return raw unless raw.is_a?(Hash)

      raw["boolean"] unless raw["boolean"].nil?
      raw["string"]  unless raw["string"].nil?
      raw["number"]  unless raw["number"].nil?

      # Return the most appropriate typed value
      if !raw["boolean"].nil?
        raw["boolean"]
      elsif !raw["string"].nil?
        raw["string"]
      elsif !raw["number"].nil?
        raw["number"]
      else
        raw.values.first
      end
    end

    # @return [String]
    def to_s
      @key
    end

    # @param data [Hash]
    # @return [Flag]
    def self.from_hash(data)
      rules_data = data["rules"] || data[:rules] || []
      rules = (rules_data.is_a?(Array) ? rules_data : [rules_data]).map { |r| Rule.from_hash(r) }

      rollout_data = data["rollout"] || data[:rollout]
      rollout      = rollout_data.is_a?(Hash) ? Rollout.from_hash(rollout_data) : nil

      new(
        version: (data["version"] || data[:version] || "").to_s,
        type:    (data["type"]    || data[:type]    || "boolean").to_s,
        key:     (data["key"]     || data[:key]     || "").to_s,
        name:    (data["name"]    || data[:name]    || "").to_s,
        target:  Target.from_hash(data["target"] || data[:target] || {}),
        rules:   rules,
        rollout: rollout
      )
    end

    # @return [Hash]
    def to_h
      h = {
        "version" => @version,
        "type"    => @type,
        "key"     => @key,
        "name"    => @name,
        "target"  => @target.to_h,
        "rules"   => @rules.map(&:to_h)
      }
      h["rollout"] = @rollout.to_h if @rollout
      h
    end
  end
end
