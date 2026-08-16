# frozen_string_literal: true

RSpec.describe Zenmanage::Rule do
  describe ".from_hash" do
    let(:criteria) do
      {
        "selector" => "attribute",
        "selectorSubtype" => "plan",
        "comparer" => "equal",
        "values" => [{ "identifier" => "pro", "type" => "static" }],
      }
    end

    it "parses a rule with an array of criteria" do
      rule = described_class.from_hash(
        "version" => "1", "description" => "Pro plan", "position" => 2,
        "criteria" => [criteria], "value" => { "version" => "1", "value" => { "boolean" => true } }
      )

      expect(rule.version).to eq("1")
      expect(rule.description).to eq("Pro plan")
      expect(rule.position).to eq(2)
      expect(rule.criteria.selector).to eq("attribute")
      expect(rule.value.value).to eq({ "boolean" => true })
    end

    it "accepts a single criteria hash instead of an array" do
      rule = described_class.from_hash("criteria" => criteria)
      expect(rule.criteria.selector_subtype).to eq("plan")
    end

    it "uses only the first condition when several are given" do
      second = criteria.merge("selectorSubtype" => "country")
      rule = described_class.from_hash("criteria" => [criteria, second])
      expect(rule.criteria.selector_subtype).to eq("plan")
    end

    it "tolerates an empty criteria array" do
      rule = described_class.from_hash("criteria" => [])
      expect(rule.criteria.selector).to eq("")
    end

    it "tolerates absent criteria" do
      rule = described_class.from_hash({})
      expect(rule.criteria.values).to eq([])
    end

    it "defaults position to zero" do
      expect(described_class.from_hash({}).position).to eq(0)
    end

    it "accepts Symbol keys" do
      rule = described_class.from_hash(version: "2", description: "Sym", position: 3)
      expect([rule.version, rule.description, rule.position]).to eq(["2", "Sym", 3])
    end
  end
end

RSpec.describe Zenmanage::Condition do
  describe ".from_hash" do
    it "reads selectorSubtype in camelCase" do
      condition = described_class.from_hash("selectorSubtype" => "plan")
      expect(condition.selector_subtype).to eq("plan")
    end

    it "reads selector_subtype in snake_case" do
      condition = described_class.from_hash("selector_subtype" => "plan")
      expect(condition.selector_subtype).to eq("plan")
    end

    it "reads selector_subtype as a Symbol key" do
      condition = described_class.from_hash(selector_subtype: "plan")
      expect(condition.selector_subtype).to eq("plan")
    end

    it "prefers camelCase when both spellings are present" do
      condition = described_class.from_hash("selectorSubtype" => "camel", "selector_subtype" => "snake")
      expect(condition.selector_subtype).to eq("camel")
    end

    it "leaves selector_subtype nil when absent" do
      expect(described_class.from_hash({}).selector_subtype).to be_nil
    end

    it "builds condition values from hashes" do
      condition = described_class.from_hash("values" => [{ "identifier" => "u-1", "type" => "static" }])
      expect(condition.values.map(&:identifier)).to eq(["u-1"])
      expect(condition.values.first.type).to eq("static")
    end

    it "builds condition values from bare strings" do
      condition = described_class.from_hash("values" => %w[u-1 u-2])
      expect(condition.values.map(&:identifier)).to eq(%w[u-1 u-2])
      expect(condition.values.first.type).to be_nil
    end

    it "stringifies condition values of any other type" do
      condition = described_class.from_hash("values" => [42])
      expect(condition.values.map(&:identifier)).to eq(["42"])
    end

    it "wraps a single bare condition value" do
      condition = described_class.from_hash("values" => "u-1")
      expect(condition.values.map(&:identifier)).to eq(["u-1"])
    end

    it "defaults selector and comparer to empty strings" do
      condition = described_class.from_hash({})
      expect([condition.selector, condition.comparer]).to eq(["", ""])
    end
  end
end
