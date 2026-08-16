# frozen_string_literal: true

module Zenmanage
  # Evaluates targeting rules against a {Context} to determine the applicable flag value.
  #
  # Supports three selector types:
  # - `"segment"` / `"context"` — matches the context identifier
  # - `"attribute"` — matches a specific context attribute value
  #
  # Supported comparers: `equal`, `not_equal`, `in`, `not_in`, `contains`,
  # `not_contains`, `starts_with`, `not_starts_with`, `ends_with`, `not_ends_with`,
  # `gt`, `gte`, `lt`, `lte`, `is_null`, `not_null`, `regex`, `not_regex`
  class RuleEngine
    OPERATORS = {
      "equal" => ->(a, e) { a == e },
      "in" => ->(a, e) { e.is_a?(Array) ? e.include?(a) : e == a },
      "not_in" => ->(a, e) { e.is_a?(Array) ? !e.include?(a) : e != a },
      "gt" => ->(a, e) { numeric?(a) && numeric?(e) && a.to_f > e.to_f },
      "gte" => ->(a, e) { numeric?(a) && numeric?(e) && a.to_f >= e.to_f },
      "lt" => ->(a, e) { numeric?(a) && numeric?(e) && a.to_f < e.to_f },
      "lte" => ->(a, e) { numeric?(a) && numeric?(e) && a.to_f <= e.to_f },
      "isnull" => ->(a, _e) { a.nil? },
      "contains" => ->(a, e) { a.is_a?(String) && e.is_a?(String) && a.include?(e) },
      "startswith" => ->(a, e) { a.is_a?(String) && e.is_a?(String) && a.start_with?(e) },
      "endswith" => ->(a, e) { a.is_a?(String) && e.is_a?(String) && a.end_with?(e) },
      "regex" => lambda { |a, e|
        begin
          a.is_a?(String) && Regexp.new(e).match?(a)
        rescue StandardError
          false
        end
      },
    }.freeze

    private_constant :OPERATORS

    # Evaluate rules for a flag against the provided context.
    #
    # Rules are sorted by position (lowest first). Returns the value of the first
    # matching rule, or `nil` if no rule matches.
    #
    # @param flag [Flag]
    # @param context [Context]
    # @return [Hash, nil] the matched rule value hash, or `nil`
    def evaluate(flag, context)
      rules = flag.rules.sort_by(&:position)

      rules.each do |rule|
        return rule.value.value if matches?(rule.criteria, context)
      end

      nil
    end

    private

    def matches?(condition, context)
      case condition.selector
      when "segment", "context"
        evaluate_identifier_condition(condition, context)
      when "attribute"
        evaluate_attribute_condition(condition, context)
      else
        false
      end
    end

    def evaluate_identifier_condition(condition, context)
      identifier = context.identifier
      return false if identifier.nil?

      applicable = condition.values.reject { |cv| type_mismatch?(cv, context.type) }

      # "in" and "not_in" compare against all values at once
      if condition.comparer.start_with?("in")
        return apply_operator(condition.comparer, identifier, applicable.map(&:identifier))
      end

      # Every other operator compares against each value in turn
      applicable.any? { |cv| apply_operator(condition.comparer, identifier, cv.identifier) }
    end

    # A condition value pinned to a different context type never applies.
    def type_mismatch?(condition_value, context_type)
      type = condition_value.type
      !type.nil? && !type.empty? && type != context_type
    end

    def evaluate_attribute_condition(condition, context)
      subtype = condition.selector_subtype
      return false if subtype.nil? || subtype.empty?

      attr = context.attribute(subtype)
      return false if attr.nil?

      base, negate = normalize_comparer(condition.comparer)
      result = attribute_matches?(base, attr.values, condition.values.map(&:identifier))

      negate ? !result : result
    end

    # Whether any attribute value satisfies +base+ against any condition value.
    def attribute_matches?(base, attribute_values, identifiers)
      # "in" and "not_in" are plain membership rather than an OPERATORS lookup
      return attribute_values.any? { |av| identifiers.include?(av) } if base == "in"

      match_any?(base, attribute_values, identifiers)
    end

    # Whether any attribute value matches any condition value under +base+.
    def match_any?(base, attribute_values, identifiers)
      op = OPERATORS[base]
      return false unless op

      attribute_values.any? { |av| identifiers.any? { |cid| op.call(av, cid) } }
    end

    # Apply an operator, handling negation and normalisation.
    def apply_operator(comparer, actual, expected)
      base, negate = normalize_comparer(comparer)
      op = OPERATORS[base]
      return false unless op

      result = op.call(actual, expected)
      negate ? !result : result
    end

    # Normalize a comparer string to canonical form, extracting negation.
    #
    # @return [Array(String, Boolean)] [canonical_name, negate?]
    def normalize_comparer(comparer)
      op = comparer.to_s.downcase.tr("- ", "")

      negate = false
      if op.start_with?("not_")
        negate = true
        op = op[4..]
      elsif op.start_with?("not")
        negate = true
        op = op[3..]
      end

      # Remove underscores for canonical comparison
      op = op.delete("_")

      [op, negate]
    end

    # Called from the OPERATORS lambdas, whose +self+ is this class (they are
    # defined in the class body), so an implicit-receiver call reaches it even
    # though it is a private class method.
    def self.numeric?(val)
      Float(val)
      true
    rescue ArgumentError, TypeError
      false
    end
    private_class_method :numeric?
  end
end
