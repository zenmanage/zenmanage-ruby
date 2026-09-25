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
  #
  # @example JSON flag
  #   config = client.flags.single("checkout-config").as_json
  class Flag
    # Flag types this release of the SDK knows how to evaluate. Any other
    # value (e.g. served by a newer API to an older SDK) is treated as
    # unparseable so the flag is dropped by {FlagManager#parse_flags} and
    # lookups fall back to the caller's default, the same as a missing flag.
    KNOWN_TYPES = %w[boolean string number json].freeze

    attr_reader :version, :type, :key, :name, :target, :rules, :rollout

    # @param version [String]
    # @param type [String] `"boolean"`, `"string"`, `"number"`, or `"json"`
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
      return truthy?(raw) unless raw.is_a?(Hash)

      bool = raw["boolean"]
      return !!bool unless bool.nil?

      # Empty strings are false, non-empty are true
      return !raw["string"].to_s.empty? if raw.key?("string")

      # Zero is false, any other number is true
      return !to_number(raw["number"]).zero? if raw.key?("number")

      # A json value is always true, regardless of its contents
      return true if raw.key?("json")

      # Fallback: judge the first value on the same terms
      truthy?(raw.values.first)
    end

    # Coerce the flag value to a String.
    #
    # @return [String]
    def as_string
      raw = @target.value.value
      if raw.is_a?(Hash)
        val = raw["string"] || raw["boolean"]&.to_s || raw["number"]&.to_s
        return val.to_s unless val.nil?
        return "" if raw.key?("json")

        return raw.values.first.to_s
      end
      raw.to_s
    end

    # Coerce the flag value to a Numeric (Integer or Float).
    #
    # @return [Numeric]
    def as_number
      raw = @target.value.value
      return to_number(raw) unless raw.is_a?(Hash)

      num = raw["number"]
      return num.is_a?(Numeric) ? num : num.to_s.to_r.to_f unless num.nil?

      str = raw["string"]
      return str.to_s.to_f unless str.nil?
      return raw["boolean"] ? 1 : 0 unless raw["boolean"].nil?
      return 0 if raw.key?("json")

      to_number(raw.values.first)
    end

    # Coerce the flag value to the decoded JSON value.
    #
    # Only recognizes the `"json"` value wrapper: returns the decoded value
    # (a Hash for a JSON object, an Array for a JSON array) for a json flag,
    # and an empty Hash for every other flag type. Also returns an empty
    # Hash if the decoded json value isn't itself a Hash or Array (a bare
    # JSON scalar) -- the same safe-zero-value behavior as calling this on
    # a non-json flag.
    #
    # @return [Hash, Array]
    def as_json
      raw = @target.value.value
      return {} unless raw.is_a?(Hash)

      val = raw["json"]
      return val if val.is_a?(Hash) || val.is_a?(Array)

      {}
    end

    # Return the raw flag value.
    #
    # @return [Object]
    def value
      raw = @target.value.value
      return raw unless raw.is_a?(Hash)

      # Return the most appropriate typed value
      return raw["boolean"] unless raw["boolean"].nil?
      return raw["string"]  unless raw["string"].nil?
      return raw["number"]  unless raw["number"].nil?
      return raw["json"]    unless raw["json"].nil?

      raw.values.first
    end

    # @return [String]
    def to_s
      @key
    end

    # @param data [Hash]
    # @return [Flag]
    # @raise [ArgumentError] if `type` is not one of {KNOWN_TYPES} — e.g. a
    #   flag type served by a newer API than this SDK release supports.
    def self.from_hash(data)
      rollout_data = HashAccess.value(data, :rollout)
      type = HashAccess.string(data, :type, "boolean")

      unless KNOWN_TYPES.include?(type)
        raise ArgumentError, "Unsupported flag type #{type.inspect} for flag #{HashAccess.string(data, :key, "")}"
      end

      new(
        version: HashAccess.string(data, :version, ""),
        type: type,
        key: HashAccess.string(data, :key, ""),
        name: HashAccess.string(data, :name, ""),
        target: Target.from_hash(HashAccess.hash(data, :target)),
        rules: HashAccess.array(data, :rules).map { |r| Rule.from_hash(r) },
        rollout: rollout_data.is_a?(Hash) ? Rollout.from_hash(rollout_data) : nil,
      )
    end

    # @return [Hash]
    def to_h
      h = {
        "version" => @version,
        "type" => @type,
        "key" => @key,
        "name" => @name,
        "target" => @target.to_h,
        "rules" => @rules.map(&:to_h),
      }
      h["rollout"] = @rollout.to_h if @rollout
      h
    end

    private

    # Truthiness used by {#as_bool}: empty strings and zero are false, anything
    # else follows plain Ruby truthiness.
    #
    # @return [Boolean]
    def truthy?(val)
      case val
      when String  then !val.empty?
      when Numeric then !val.zero?
      else              !!val
      end
    end

    # @return [Numeric]
    def to_number(val)
      val.is_a?(Numeric) ? val : val.to_s.to_f
    end
  end
end
