# frozen_string_literal: true

RSpec.describe Zenmanage::Rollout do
  describe "#initialize" do
    subject(:rollout) do
      described_class.new(
        target:     Zenmanage::Target.new(value: Zenmanage::RuleValue.new("1", { "boolean" => true })),
        rules:      [],
        percentage: "50",
        salt:       :my_salt,
        status:     :active
      )
    end

    it "coerces percentage to an integer" do
      expect(rollout.percentage).to eq(50)
    end

    it "coerces salt to a string" do
      expect(rollout.salt).to eq("my_salt")
    end

    it "coerces status to a string" do
      expect(rollout.status).to eq("active")
    end

    it "wraps a single rule in an array" do
      target = Zenmanage::Target.new(value: Zenmanage::RuleValue.new("1", {}))
      solo   = described_class.new(target: target, rules: nil, percentage: 10, salt: "s")
      expect(solo.rules).to eq([])
    end

    it "defaults status to active" do
      target = Zenmanage::Target.new(value: Zenmanage::RuleValue.new("1", {}))
      r      = described_class.new(target: target, rules: [], percentage: 10, salt: "s")
      expect(r.status).to eq("active")
    end
  end

  describe ".from_hash" do
    let(:data) do
      {
        "target" => {
          "version" => "1",
          "value"   => { "version" => "1", "value" => { "boolean" => true } },
        },
        "rules" => [
          {
            "version"     => "1",
            "description" => "VIP users",
            "position"    => 1,
            "criteria"    => { "selector" => "attribute", "selectorSubtype" => "tier", "comparer" => "equal", "values" => [] },
            "value"       => { "version" => "1", "value" => { "boolean" => false } },
          },
        ],
        "percentage" => 25,
        "salt"       => "rollout-salt",
        "status"     => "active",
      }
    end

    it "parses the target" do
      rollout = described_class.from_hash(data)
      expect(rollout.target).to be_a(Zenmanage::Target)
    end

    it "parses the rules array" do
      rollout = described_class.from_hash(data)
      expect(rollout.rules.length).to eq(1)
      expect(rollout.rules.first).to be_a(Zenmanage::Rule)
    end

    it "parses the percentage" do
      rollout = described_class.from_hash(data)
      expect(rollout.percentage).to eq(25)
    end

    it "parses the salt" do
      rollout = described_class.from_hash(data)
      expect(rollout.salt).to eq("rollout-salt")
    end

    it "wraps a single rule hash (not an array) into an array" do
      single_rule_data = data.merge("rules" => data["rules"].first)
      rollout = described_class.from_hash(single_rule_data)
      expect(rollout.rules.length).to eq(1)
    end

    it "supports symbol keys" do
      symbol_data = {
        target:     data["target"],
        rules:      [],
        percentage: 75,
        salt:       "sym-salt",
        status:     "active",
      }
      rollout = described_class.from_hash(symbol_data)
      expect(rollout.percentage).to eq(75)
      expect(rollout.salt).to eq("sym-salt")
    end

    it "defaults percentage, salt, rules, and status when missing" do
      minimal = { "target" => data["target"] }
      rollout = described_class.from_hash(minimal)
      expect(rollout.percentage).to eq(0)
      expect(rollout.salt).to eq("")
      expect(rollout.rules).to eq([])
      expect(rollout.status).to eq("active")
    end
  end

  describe "#to_h" do
    it "round-trips via from_hash" do
      original_data = {
        "target"     => { "version" => "1", "value" => { "version" => "1", "value" => { "boolean" => true } } },
        "rules"      => [],
        "percentage" => 40,
        "salt"       => "s",
        "status"     => "active",
      }
      rollout = described_class.from_hash(original_data)
      h       = rollout.to_h

      expect(h["percentage"]).to eq(40)
      expect(h["salt"]).to eq("s")
      expect(h["status"]).to eq("active")
      expect(h["target"]).to be_a(Hash)
      expect(h["rules"]).to eq([])
    end
  end
end
