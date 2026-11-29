# frozen_string_literal: true

module Zenmanage
  # Represents a single condition value in a rule (e.g., a segment identifier or attribute value).
  # @api private
  class ConditionValue
    attr_reader :identifier, :type

    def initialize(identifier, type = nil)
      @identifier = identifier.to_s
      @type       = type&.to_s
    end

    def self.from_hash(data)
      new(HashAccess.string(data, :identifier, ""), HashAccess.string(data, :type))
    end
  end

  # Represents a rule condition (criteria for matching a context).
  # @api private
  class Condition
    attr_reader :selector, :selector_subtype, :comparer, :values

    # @param selector [String] one of `"segment"`, `"context"`, `"attribute"`
    # @param selector_subtype [String, nil] attribute name for attribute selectors
    # @param comparer [String] operator (e.g., `"equal"`, `"contains"`)
    # @param values [Array<ConditionValue>]
    # @param readable_values [Boolean] false when the payload's values were missing or
    #   held something that names nobody
    def initialize(selector:, comparer:, selector_subtype: nil, values: [], readable_values: true)
      @selector         = selector
      @selector_subtype = selector_subtype
      @comparer         = comparer
      @values           = Array(values)
      @readable_values  = readable_values
    end

    # @return [Boolean]
    def readable_values?
      @readable_values
    end

    def self.from_hash(data)
      values = HashAccess.array(data, :values).map do |v|
        v.is_a?(Hash) ? ConditionValue.from_hash(v) : ConditionValue.new(v.to_s)
      end

      new(
        selector: HashAccess.string(data, :selector, ""),
        selector_subtype: (data["selectorSubtype"] || HashAccess.value(data, :selector_subtype))&.to_s,
        comparer: HashAccess.string(data, :comparer, ""),
        values: values,
        readable_values: readable?(HashAccess.value(data, :values)),
      )
    end

    # Whether every entry of a payload's values names something: a string, or a hash
    # with a string identifier.
    def self.readable?(raw)
      return false if raw.nil?

      entries = raw.is_a?(Array) ? raw : [raw]
      entries.all? do |entry|
        entry.is_a?(String) || (entry.is_a?(Hash) && HashAccess.value(entry, :identifier).is_a?(String))
      end
    end
    private_class_method :readable?

    def to_h
      {
        "selector" => @selector,
        "selector_subtype" => @selector_subtype,
        "comparer" => @comparer,
        "values" => @values.map { |v| { "identifier" => v.identifier, "type" => v.type } },
      }
    end
  end

  # Represents the value component of a rule or target.
  # @api private
  class RuleValue
    attr_reader :version, :value

    def initialize(version, value)
      @version = version.to_s
      @value   = value
    end

    def self.from_hash(data)
      new(HashAccess.string(data, :version, ""), HashAccess.value(data, :value))
    end

    def to_h
      { "version" => @version, "value" => @value }
    end
  end

  # Represents a single targeting rule on a flag.
  # @api private
  class Rule
    attr_reader :version, :description, :criteria, :position, :value

    def initialize(version:, description:, criteria:, position:, value:)
      @version     = version.to_s
      @description = description.to_s
      @criteria    = criteria
      @position    = position.to_i
      @value       = value
    end

    def self.from_hash(data)
      new(
        version: HashAccess.string(data, :version, ""),
        description: HashAccess.string(data, :description, ""),
        criteria: Condition.from_hash(criteria_hash(data)),
        position: HashAccess.integer(data, :position),
        value: RuleValue.from_hash(HashAccess.hash(data, :value)),
      )
    end

    # Criteria arrive either as an array of condition hashes or as a single
    # condition hash; only the first condition is used either way.
    #
    # @return [Hash]
    def self.criteria_hash(data)
      criteria = HashAccess.hash(data, :criteria)
      criteria = criteria.first if criteria.is_a?(Array)
      criteria || {}
    end
    private_class_method :criteria_hash

    def to_h
      {
        "version" => @version,
        "description" => @description,
        "criteria" => @criteria.to_h,
        "position" => @position,
        "value" => @value.to_h,
      }
    end
  end
end
