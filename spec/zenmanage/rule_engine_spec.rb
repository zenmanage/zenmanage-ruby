# frozen_string_literal: true

RSpec.describe Zenmanage::RuleEngine do
  subject(:engine) { described_class.new }

  def flag_with_rules(rules_data)
    flag_hash = {
      "version" => "1",
      "type" => "boolean",
      "key" => "test-flag",
      "name" => "Test Flag",
      "target" => {
        "version" => "1",
        "expiredAt" => nil,
        "publishedAt" => "2024-01-01T00:00:00Z",
        "scheduledAt" => nil,
        "value" => { "version" => "1", "value" => { "boolean" => false } },
      },
      "rules" => rules_data,
    }
    Zenmanage::Flag.from_hash(flag_hash)
  end

  def rule_hash(position:, comparer:, selector:, values:, selector_subtype: nil, result: true)
    {
      "version" => "1",
      "description" => "Test rule",
      "position" => position,
      "criteria" => [
        {
          "selector" => selector,
          "selectorSubtype" => selector_subtype,
          "comparer" => comparer,
          "values" => values.map { |v| { "identifier" => v, "type" => nil } },
        },
      ],
      "value" => { "version" => "1", "value" => { "boolean" => result } },
    }
  end

  # Like rule_hash, but each value is an [identifier, type] pair so the
  # context-type filtering can be exercised.
  def typed_rule_hash(comparer:, values:, selector: "context")
    {
      "version" => "1",
      "description" => "Typed rule",
      "position" => 1,
      "criteria" => [
        {
          "selector" => selector,
          "selectorSubtype" => nil,
          "comparer" => comparer,
          "values" => values.map { |identifier, type| { "identifier" => identifier, "type" => type } },
        },
      ],
      "value" => { "version" => "1", "value" => { "boolean" => true } },
    }
  end

  describe "#evaluate" do
    context "with context/segment selector" do
      let(:context) { Zenmanage::Context.new("user", identifier: "user-123", name: "Alice") }

      it "matches when identifier is in the values list" do
        rule = rule_hash(position: 1, selector: "context", comparer: "in",
                         values: %w[user-123 user-456])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
        expect(result["boolean"]).to be(true)
      end

      it "does not match when identifier is not in values" do
        rule = rule_hash(position: 1, selector: "segment", comparer: "equal",
                         values: ["other-user"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end

      it "returns nil when the context has no identifier" do
        rule = rule_hash(position: 1, selector: "context", comparer: "in", values: ["user-123"])
        result = engine.evaluate(flag_with_rules([rule]), Zenmanage::Context.new("user"))
        expect(result).to be_nil
      end

      # Condition values may be pinned to a context type; those that name a
      # different type are skipped rather than compared.
      it "ignores values pinned to another context type under 'in'" do
        rule = typed_rule_hash(comparer: "in", values: [%w[user-123 org]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "ignores values pinned to another context type under 'equal'" do
        rule = typed_rule_hash(comparer: "equal", values: [%w[user-123 org]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "matches values pinned to the context's own type" do
        rule = typed_rule_hash(comparer: "in", values: [%w[user-123 user]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "matches values with an empty type" do
        rule = typed_rule_hash(comparer: "equal", values: [["user-123", ""]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "compares only the applicable values when types are mixed" do
        rule = typed_rule_hash(comparer: "in", values: [%w[user-123 org], ["user-999", nil]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end
    end

    context "with attribute selector" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("plan", %w[pro enterprise]))
        ctx
      end

      it "matches with 'equal' comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "equal", values: ["pro"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end

      it "matches with 'in' comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "in", values: %w[starter pro])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end

      it "does not match with 'not_equal' when value present" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_equal", values: ["pro"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end

      it "matches with 'not_in' when no value is in the list" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_in", values: %w[starter free])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "does not match with 'not_in' when a value is in the list" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_in", values: %w[starter pro])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match when the context lacks the attribute" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "country",
                         comparer: "equal", values: ["US"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match when the rule names no attribute" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: nil,
                         comparer: "equal", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match when the rule names an empty attribute" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "",
                         comparer: "equal", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      # Unknown comparers have no operator to apply, so they never match — but
      # a negated unknown comparer still inverts that to a match.
      it "does not match on an unrecognised comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "sounds_like", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "matches on a negated unrecognised comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_sounds_like", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "does not match on an unrecognised selector" do
        rule = rule_hash(position: 1, selector: "planet", selector_subtype: "plan",
                         comparer: "equal", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end
    end

    context "with contains comparer" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("email", ["alice@example.com"]))
        ctx
      end

      it "matches when attribute value contains the substring" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "email",
                         comparer: "contains", values: ["example.com"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end
    end

    context "with startswith comparer" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("plan", ["enterprise-plus"]))
        ctx
      end

      it "matches when attribute value starts with the prefix" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "startswith", values: ["enterprise"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end
    end

    context "with numeric comparers" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("age", ["25"]))
        ctx
      end

      it "matches gt when value > threshold" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "age",
                         comparer: "gt", values: ["18"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end

      it "does not match gt when value <= threshold" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "age",
                         comparer: "gt", values: ["30"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end

      it "matches gte when value >= threshold" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "age",
                         comparer: "gte", values: ["25"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end
    end

    context "with multiple rules" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("plan", ["pro"]))
        ctx
      end

      it "returns the first matching rule in position order" do
        rule1 = rule_hash(position: 2, selector: "attribute", selector_subtype: "plan",
                          comparer: "equal", values: ["pro"], result: false)
        rule2 = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                          comparer: "equal", values: ["pro"], result: true)
        result = engine.evaluate(flag_with_rules([rule1, rule2]), context)
        expect(result["boolean"]).to be(true) # position 1 wins
      end
    end

    context "with no matching rules" do
      let(:context) { Zenmanage::Context.new("user") }

      it "returns nil" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "equal", values: ["pro"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end
    end
  end
end
