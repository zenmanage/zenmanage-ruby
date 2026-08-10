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
      identifier = (data["identifier"] || data[:identifier] || "").to_s
      type       = (data["type"] || data[:type])&.to_s
      new(identifier, type)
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
    def initialize(selector:, selector_subtype: nil, comparer:, values: [])
      @selector         = selector
      @selector_subtype = selector_subtype
      @comparer         = comparer
      @values           = Array(values)
    end

    def self.from_hash(data)
      vals = data["values"] || data[:values] || []
      values = (vals.is_a?(Array) ? vals : [vals]).map do |v|
        case v
        when Hash   then ConditionValue.from_hash(v)
        when String then ConditionValue.new(v)
        else             ConditionValue.new(v.to_s)
        end
      end

      new(
        selector:         (data["selector"] || data[:selector] || "").to_s,
        selector_subtype: (data["selectorSubtype"] || data["selector_subtype"] || data[:selector_subtype])&.to_s,
        comparer:         (data["comparer"] || data[:comparer] || "").to_s,
        values:           values
      )
    end

    def to_h
      {
        "selector"         => @selector,
        "selector_subtype" => @selector_subtype,
        "comparer"         => @comparer,
        "values"           => @values.map { |v| { "identifier" => v.identifier, "type" => v.type } }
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
      new(
        (data["version"] || data[:version] || "").to_s,
        data["value"] || data[:value]
      )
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
      # criteria can be an array of condition hashes or a single condition hash
      criteria_data = data["criteria"] || data[:criteria]
      if criteria_data.is_a?(Array)
        criteria_data = criteria_data.first || {}
      end
      criteria_data ||= {}

      new(
        version:     (data["version"] || data[:version] || "").to_s,
        description: (data["description"] || data[:description] || "").to_s,
        criteria:    Condition.from_hash(criteria_data),
        position:    (data["position"] || data[:position] || 0).to_i,
        value:       RuleValue.from_hash(data["value"] || data[:value] || {})
      )
    end

    def to_h
      {
        "version"     => @version,
        "description" => @description,
        "criteria"    => @criteria.to_h,
        "position"    => @position,
        "value"       => @value.to_h
      }
    end
  end
end
