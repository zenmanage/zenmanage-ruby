# frozen_string_literal: true

module Zenmanage
  # Represents a feature flag with its metadata, rules, and evaluated target value.
  #
  # Instances are returned by {FlagManager#single} and {FlagManager#all}.
  #
  # A flag from {FlagManager#all} reports its usage the first time its value is read, with {#value},
  # {#enabled?} or one of the +as_+ methods. Nothing else reports: not its attributes, and not {#to_h}.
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
    # @param target [Target, nil] the evaluated target value. `nil` for a flag whose only
    #   published value is in its rollout: it has no value of its own, so a context outside
    #   the rollout is not served it.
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

    # A copy of this flag that sends a report when its value is first read.
    #
    # @api private
    # @return [Flag]
    def reporting_when_read(&send_report)
      dup.tap { |copy| copy.usage_report = UsageReport.new(&send_report) }
    end

    # Whether the flag holds a value of its own type to serve. A value that wraps
    # something else, such as a string flag whose value is `{"duration" => "PT5S"}`,
    # is not readable, and neither is a json value that isn't an object or an array,
    # since {#as_json} can't return it. A value that isn't wrapped at all is.
    #
    # @return [Boolean]
    def readable_value?
      return false if @target.nil?

      raw = @target.value.value
      return true unless raw.is_a?(Hash)

      case @type
      when "boolean" then [true, false].include?(raw["boolean"])
      when "string"  then raw["string"].is_a?(String)
      when "number"  then raw["number"].is_a?(Numeric)
      else                raw["json"].is_a?(Hash) || raw["json"].is_a?(Array)
      end
    end

    # Whether a boolean flag is on. Always `false` for string, number and json flags.
    #
    # @return [Boolean]
    def enabled?
      mark_read
      @type == "boolean" && as_bool
    end

    # The flag value as a boolean.
    #
    # A boolean flag returns its value. Every other type returns `true`, whatever its
    # value is (the cross-SDK coercion contract); use {#enabled?} to ask whether a
    # boolean flag is on.
    #
    # @return [Boolean]
    def as_bool
      mark_read
      raw = @target.value.value
      return truthy?(raw) unless raw.is_a?(Hash)
      return !!raw["boolean"] if raw.key?("boolean")
      return true if wrapped?(raw)

      truthy?(raw.values.first)
    end

    # The value of a string flag. Empty for boolean, number and json flags.
    #
    # @return [String]
    def as_string
      mark_read
      raw = @target.value.value
      return raw.to_s unless raw.is_a?(Hash)
      return raw["string"].to_s if raw.key?("string")
      return "" if wrapped?(raw)

      raw.values.first.to_s
    end

    # The value of a number flag. `0` for boolean, string and json flags.
    #
    # @return [Numeric]
    def as_number
      mark_read
      raw = @target.value.value
      return to_number(raw) unless raw.is_a?(Hash)
      return to_number(raw["number"]) if raw.key?("number")
      return 0 if wrapped?(raw)

      to_number(raw.values.first)
    end

    # The decoded value of a json flag: a Hash for a JSON object, an Array for a JSON
    # array. An empty Hash for boolean, string and number flags, and for a json value
    # that is a bare scalar.
    #
    # Rails' JSON encoder also calls `as_json`, so `render json: flag` renders this
    # value. To send a whole flag, render {#to_h}. Serializers that pass an options
    # argument get {#to_h}.
    #
    # @return [Hash, Array]
    def as_json(*serializer_options)
      return to_h unless serializer_options.empty?

      mark_read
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
      mark_read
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
    # @raise [ArgumentError] if `type` is missing or not one of {KNOWN_TYPES} (e.g. a
    #   flag type served by a newer API than this SDK release supports), or if the flag
    #   or its rollout has no value to serve.
    def self.from_hash(data)
      type, rollout_data = readable_parts(data)
      target_data = HashAccess.value(data, :target)

      new(
        version: HashAccess.string(data, :version, ""),
        type: type,
        key: HashAccess.string(data, :key, ""),
        name: HashAccess.string(data, :name, ""),
        # A flag with no value of its own keeps no target; only its rollout can serve it.
        target: Target.value?(target_data) ? Target.from_hash(HashAccess.hash(data, :target)) : nil,
        rules: HashAccess.array(data, :rules).map { |r| Rule.from_hash(r) },
        rollout: rollout_data.is_a?(Hash) ? Rollout.from_hash(rollout_data) : nil,
      )
    end

    # The type and rollout of a payload, once it's known that the flag can be read.
    #
    # @return [Array(String, Object)]
    # @raise [ArgumentError] if it can't
    def self.readable_parts(data)
      type = HashAccess.string(data, :type)
      key = HashAccess.string(data, :key, "")
      raise ArgumentError, "Unsupported flag type #{type.inspect} for flag #{key}" unless KNOWN_TYPES.include?(type)

      # A flag with no value of its own is kept when its rollout has one, as in the JavaScript
      # SDK. A rollout with no value of its own is ignored, rules and all, as in the JavaScript,
      # Java and Kotlin SDKs. One whose value this release can't read still counts: it makes the
      # flag missing for the contexts it serves.
      rollout_data = HashAccess.value(data, :rollout)
      rollout_data = nil if rollout_data.is_a?(Hash) && holds_nothing?(HashAccess.value(rollout_data, :target))
      source = rollout_data.is_a?(Hash) ? rollout_data : data
      raise ArgumentError, "No value for flag #{key}" unless Target.value?(HashAccess.value(source, :target))

      [type, rollout_data]
    end
    private_class_method :readable_parts

    # Whether a raw target has nothing in it: absent, `nil`, `[]` or `{}`, or no value or an empty
    # one. A value that is there but isn't an object, such as a String, is not nothing: it is one
    # this release can't read.
    #
    # @return [Boolean]
    def self.holds_nothing?(target)
      return true if blank?(target)
      return false unless target.is_a?(Hash)

      wrapper = HashAccess.value(target, :value)
      return true if blank?(wrapper)

      wrapper.is_a?(Hash) && nothing_inside?(wrapper.fetch("value") { wrapper[:value] })
    end
    private_class_method :holds_nothing?

    def self.nothing_inside?(inner)
      blank?(inner) || (inner.is_a?(Hash) && inner.values.all?(&:nil?))
    end
    private_class_method :nothing_inside?

    def self.blank?(value)
      value.nil? || ((value.is_a?(Hash) || value.is_a?(Array)) && value.empty?)
    end
    private_class_method :blank?

    # @return [Hash]
    def to_h
      h = {
        "version" => @version,
        "type" => @type,
        "key" => @key,
        "name" => @name,
        "target" => @target ? @target.to_h : {},
        "rules" => @rules.map(&:to_h),
      }
      h["rollout"] = @rollout.to_h if @rollout
      h
    end

    protected

    attr_writer :usage_report

    private

    def mark_read
      @usage_report&.send_once
    end

    # Whether a value Hash is one of the wrappers this release knows.
    #
    # @return [Boolean]
    def wrapped?(raw)
      KNOWN_TYPES.any? { |type| raw.key?(type) }
    end

    # Truthiness for a value with no recognised wrapper: empty strings and zero are
    # false, anything else follows plain Ruby truthiness.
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
