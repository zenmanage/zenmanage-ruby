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
