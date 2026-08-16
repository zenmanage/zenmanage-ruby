# frozen_string_literal: true

RSpec.describe Zenmanage::Attribute do
  describe "#initialize" do
    it "stores the key" do
      attr = described_class.new("plan", ["pro"])
      expect(attr.key).to eq("plan")
    end

    it "stringifies values" do
      attr = described_class.new("rank", [1, 2])
      expect(attr.values).to eq(%w[1 2])
    end

    it "wraps a single value into an array" do
      attr = described_class.new("plan", "pro")
      expect(attr.values).to eq(["pro"])
    end

    it "defaults to an empty array of values" do
      attr = described_class.new("plan")
      expect(attr.values).to eq([])
    end
  end

  describe "#matches?" do
    subject(:attr) { described_class.new("plan", %w[pro enterprise]) }

    it "returns false when the key does not match" do
      expect(attr.matches?("country")).to be(false)
    end

    it "returns true when only the key is given and it matches" do
      expect(attr.matches?("plan")).to be(true)
    end

    it "returns true when the key and value both match" do
      expect(attr.matches?("plan", "pro")).to be(true)
    end

    it "returns false when the key matches but the value does not" do
      expect(attr.matches?("plan", "free")).to be(false)
    end

    it "coerces the given value to a string before comparing" do
      numeric_attr = described_class.new("rank", ["1"])
      expect(numeric_attr.matches?("rank", 1)).to be(true)
    end
  end

  describe "#to_s" do
    it "formats as key:value1,value2" do
      attr = described_class.new("country", %w[US CA])
      expect(attr.to_s).to eq("country:US,CA")
    end
  end

  describe "#to_h" do
    it "returns a hash with key and wrapped values" do
      attr = described_class.new("plan", ["pro"])
      expect(attr.to_h).to eq("key" => "plan", "values" => [{ "value" => "pro" }])
    end
  end

  describe "#as_json" do
    it "is an alias for to_h" do
      attr = described_class.new("plan", ["pro"])
      expect(attr.as_json).to eq(attr.to_h)
    end
  end

  describe ".from_hash" do
    it "parses key and values from hash-of-hashes" do
      attr = described_class.from_hash("key" => "plan", "values" => [{ "value" => "pro" }, { "value" => "enterprise" }])
      expect(attr.key).to eq("plan")
      expect(attr.values).to eq(%w[pro enterprise])
    end

    it "parses values given as plain strings" do
      attr = described_class.from_hash("key" => "plan", "values" => %w[pro enterprise])
      expect(attr.values).to eq(%w[pro enterprise])
    end

    it "wraps a single (non-array) value" do
      attr = described_class.from_hash("key" => "plan", "values" => { "value" => "pro" })
      expect(attr.values).to eq(["pro"])
    end

    it "supports symbol keys" do
      attr = described_class.from_hash(key: "plan", values: [{ value: "pro" }])
      expect(attr.key).to eq("plan")
      expect(attr.values).to eq(["pro"])
    end

    it "defaults to an empty key and values when missing" do
      attr = described_class.from_hash({})
      expect(attr.key).to eq("")
      expect(attr.values).to eq([])
    end

    it "skips entries that are neither Hash nor String" do
      attr = described_class.from_hash("key" => "plan", "values" => [1, nil, { "value" => "pro" }])
      expect(attr.values).to eq(["pro"])
    end
  end
end
