# frozen_string_literal: true

module Zenmanage
  # Evaluates targeting rules against a {Context} to determine the applicable flag value.
  #
  # Supports three selector types:
  # - `"context"` — compares the context identifier (and type) with the rule's contexts
  # - `"segment"` — checks whether the context belongs to the rule's segment members
  # - `"attribute"` — compares the values of one context attribute
  #
  # Supported comparers: `equal`, `notequal`, `in`, `notin`, `contains`, `notcontains`,
  # `startswith`, `notstartswith`, `endswith`, `notendswith`, `gt`, `gte`, `lt`, `lte`,
  # `isnull`, `notnull`, `regex`, `notregex`. Underscores, hyphens, spaces and case are
  # ignored, so `not_equal` and `notequal` are the same comparer.
  #
  # The semantics follow the Zenmanage API's own rule evaluation: `equal`, `contains` and
  # the other single-value comparers use the rule's first value, and a negated comparer
  # matches a context that doesn't carry the attribute at all.
  #
  # A rules file can list the identifiers of its context and segment rules as digests. It says
  # so with an {IdentifierHash}, and the engine then compares the digest of the context's
  # identifier instead of the identifier.
  class RuleEngine
    # Each comparer as its positive operator and whether it negates the result.
    COMPARERS = {
      "equal" => [:equal, false], "notequal" => [:equal, true],
      "in" => [:in, false], "notin" => [:in, true],
      "contains" => [:contains, false], "notcontains" => [:contains, true],
      "startswith" => [:startswith, false], "notstartswith" => [:startswith, true],
      "endswith" => [:endswith, false], "notendswith" => [:endswith, true],
      "regex" => [:regex, false], "notregex" => [:regex, true],
      "isnull" => [:null, false], "notnull" => [:null, true],
      "gt" => [:gt, false], "gte" => [:gte, false],
      "lt" => [:lt, false], "lte" => [:lte, false]
    }.freeze

    NUMERIC_OPERATORS = { gt: :>, gte: :>=, lt: :<, lte: :<= }.freeze

    # What a context or segment rule can ask of a file that lists digests: whether the context's
    # digest is one of them. Any other comparer needs the identifier itself.
    DIGEST_OPERATORS = %i[equal in].freeze

    private_constant :COMPARERS, :NUMERIC_OPERATORS, :DIGEST_OPERATORS

    # Evaluate rules for a flag against the provided context.
    #
    # Rules are sorted by position (lowest first); rules that share a position keep the
    # order they arrived in. Returns the value of the first matching rule, or `nil` if no
    # rule matches.
    #
    # @param flag [Flag]
    # @param context [Context]
    # @param identifier_hash [IdentifierHash, nil] the marker of the rules file the flag came
    #   from, when it lists identifiers as digests
    # @return [Hash, nil] the matched rule value hash, or `nil`
    def evaluate(flag, context, identifier_hash = nil)
      rules = flag.rules.sort_by.with_index { |rule, index| [rule.position, index] }

      rules.find { |rule| matches?(rule.criteria, context, identifier_hash) }&.value&.value
    end

    private

    def matches?(condition, context, identifier_hash)
      operator, negated = COMPARERS[condition.comparer.to_s.downcase.delete("_\\- ")]
      # A comparer this release doesn't know never matches, negated or not.
      return false unless operator

      case condition.selector
      when "context", "segment" then identifier_matches?(condition, context, operator, negated, identifier_hash)
      when "attribute" then attribute_matches?(condition, context, operator, negated)
      else false
      end
    end

    def identifier_matches?(condition, context, operator, negated, identifier_hash)
      # `isnull` and `notnull` only mean something for an attribute. Without an identifier there
      # is nothing to compare, hashed or not, so not even a negated rule matches.
      return false if operator == :null || context.identifier.to_s.empty? || unreadable_segment?(condition)

      identifier = comparable_identifier(context, operator, identifier_hash)
      return false if identifier.nil?

      # An empty segment has no members, so everyone is outside it. An empty context
      # rule names nobody to compare with.
      return negated && condition.selector == "segment" if condition.values.empty?

      listed?(candidates(condition, operator), context, identifier, operator) != negated
    end

    # The identifier to look for in the rule's values: the context's own, or its digest when the
    # file lists digests. `nil` when the rule can't be answered, so it matches nothing, negated
    # or not: the file's marker is one this release can't use, or the comparer needs the
    # identifier itself.
    def comparable_identifier(context, operator, identifier_hash)
      identifier = context.identifier
      return identifier if identifier_hash.nil?
      return nil unless identifier_hash.usable? && DIGEST_OPERATORS.include?(operator)

      # Only text is hashed. Anything else is left as it is, so it can't equal a digest.
      identifier.is_a?(String) ? identifier_hash.digest(identifier) : identifier
    end

    # A missing or unreadable member list isn't an empty segment: nothing matches it,
    # negated or not.
    def unreadable_segment?(condition)
      condition.selector == "segment" && !condition.readable_values?
    end

    # A segment is a membership list, so every member counts under `equal` too.
    def candidates(condition, operator)
      return condition.values unless operator == :equal && condition.selector == "context"

      condition.values.first(1)
    end

    def listed?(values, context, identifier, operator)
      values.any? do |value|
        applies_to?(value, context) && satisfies?(operator, identifier, [value.identifier])
      end
    end

    # A condition value pinned to a different context type never applies.
    def applies_to?(condition_value, context)
      type = condition_value.type
      type.nil? || type.empty? || type == context.type
    end

    def attribute_matches?(condition, context, operator, negated)
      name = condition.selector_subtype
      return false if name.nil? || name.empty?

      attribute = context.attribute(name)
      return null?(attribute) != negated if operator == :null
      # An absent attribute matches no value, so only a negated comparer matches it.
      return negated if attribute.nil?

      expected = condition.values.map(&:identifier)
      return false unless comparable?(operator, expected)

      attribute.values.any? { |actual| satisfies?(operator, actual, expected) } != negated
    end

    # An absent attribute counts as null.
    def null?(attribute)
      attribute.nil? || attribute.values.all?(&:empty?)
    end

    def comparable?(operator, expected)
      return false if expected.empty?

      operator == :in || !expected.first.empty?
    end

    # Whether one actual value satisfies the positive +operator+. Only `in` looks past
    # the first expected value.
    def satisfies?(operator, actual, expected)
      value = expected.first

      case operator
      when :in then expected.include?(actual)
      when :equal then actual == value
      when :contains then actual.include?(value)
      when :startswith then actual.start_with?(value)
      when :endswith then actual.end_with?(value)
      when :regex then regex_match?(actual, value)
      else compare_numbers(NUMERIC_OPERATORS.fetch(operator), actual, value)
      end
    end

    def regex_match?(actual, pattern)
      Regexp.new(pattern).match?(actual)
    rescue RegexpError
      false
    end

    def compare_numbers(comparison, actual, expected)
      left = Float(actual, exception: false)
      right = Float(expected, exception: false)

      !left.nil? && !right.nil? && left.public_send(comparison, right)
    end
  end
end
