# frozen_string_literal: true

RSpec.describe Zenmanage::HashAccess do
  describe ".value" do
    it "reads a String key" do
      expect(described_class.value({ "key" => "v" }, :key)).to eq("v")
    end

    it "reads a Symbol key" do
      expect(described_class.value({ key: "v" }, :key)).to eq("v")
    end

    it "accepts a String key name" do
      expect(described_class.value({ key: "v" }, "key")).to eq("v")
    end

    it "prefers the String key when both are present" do
      expect(described_class.value({ "key" => "string", key: "symbol" }, :key)).to eq("string")
    end

    it "returns nil when absent and no default is given" do
      expect(described_class.value({}, :key)).to be_nil
    end

    it "returns the default when absent" do
      expect(described_class.value({}, :key, "fallback")).to eq("fallback")
    end

    # Preserves the `data["k"] || data[:k] || default` semantics this replaced.
    it "falls through to the default for false" do
      expect(described_class.value({ "key" => false }, :key, "fallback")).to eq("fallback")
    end

    it "falls through to the default for nil" do
      expect(described_class.value({ "key" => nil }, :key, "fallback")).to eq("fallback")
    end

    it "does not fall through for zero" do
      expect(described_class.value({ "key" => 0 }, :key, "fallback")).to eq(0)
    end
  end

  describe ".string" do
    it "coerces the value to a String" do
      expect(described_class.string({ "key" => 12 }, :key)).to eq("12")
    end

    it "returns nil when absent and no default is given" do
      expect(described_class.string({}, :key)).to be_nil
    end

    it "returns the default when absent" do
      expect(described_class.string({}, :key, "user")).to eq("user")
    end
  end

  describe ".integer" do
    it "coerces the value to an Integer" do
      expect(described_class.integer({ "key" => "42" }, :key)).to eq(42)
    end

    it "defaults to zero" do
      expect(described_class.integer({}, :key)).to eq(0)
    end

    it "honours an explicit default" do
      expect(described_class.integer({}, :key, 7)).to eq(7)
    end
  end

  describe ".array" do
    it "returns an array value as-is" do
      expect(described_class.array({ "key" => [1, 2] }, :key)).to eq([1, 2])
    end

    it "wraps a bare value in an array" do
      expect(described_class.array({ "key" => 1 }, :key)).to eq([1])
    end

    it "returns an empty array when absent" do
      expect(described_class.array({}, :key)).to eq([])
    end
  end

  describe ".hash" do
    it "returns the value when present" do
      expect(described_class.hash({ "key" => { "a" => 1 } }, :key)).to eq({ "a" => 1 })
    end

    it "returns an empty hash when absent" do
      expect(described_class.hash({}, :key)).to eq({})
    end
  end

  describe ".attribute_values" do
    it "extracts values from wrapper hashes" do
      data = { "values" => [{ "value" => "pro" }, { value: "enterprise" }] }
      expect(described_class.attribute_values(data)).to eq(%w[pro enterprise])
    end

    it "passes bare strings through" do
      expect(described_class.attribute_values({ "values" => %w[us ca] })).to eq(%w[us ca])
    end

    it "stringifies wrapped non-String values" do
      expect(described_class.attribute_values({ "values" => [{ "value" => 5 }] })).to eq(["5"])
    end

    it "wraps a single bare value" do
      expect(described_class.attribute_values({ "values" => "pro" })).to eq(["pro"])
    end

    it "drops entries that are neither a Hash nor a String" do
      expect(described_class.attribute_values({ "values" => [1, nil, "ok"] })).to eq(["ok"])
    end

    it "drops wrapper hashes with no value" do
      expect(described_class.attribute_values({ "values" => [{ "other" => "x" }] })).to eq([])
    end

    it "returns an empty array when values are absent" do
      expect(described_class.attribute_values({})).to eq([])
    end
  end
end
