# frozen_string_literal: true

RSpec.describe Zenmanage::Context do
  describe ".new" do
    it "creates a context with type" do
      ctx = described_class.new("user")
      expect(ctx.type).to eq("user")
    end

    it "accepts identifier and name" do
      ctx = described_class.new("user", identifier: "u-1", name: "Alice")
      expect(ctx.identifier).to eq("u-1")
      expect(ctx.name).to eq("Alice")
    end

    it "has id as alias for identifier" do
      ctx = described_class.new("user", identifier: "u-1")
      expect(ctx.id).to eq("u-1")
    end

    it "starts with empty attributes" do
      ctx = described_class.new("user")
      expect(ctx.attributes).to be_empty
    end
  end

  describe ".single" do
    it "creates a context with type and identifier" do
      ctx = described_class.single("user", "u-42", name: "Bob")
      expect(ctx.type).to eq("user")
      expect(ctx.identifier).to eq("u-42")
      expect(ctx.name).to eq("Bob")
    end
  end

  describe ".from_hash" do
    let(:hash) do
      {
        "type" => "org",
        "identifier" => "org-99",
        "name" => "Acme Corp",
        "attributes" => [
          { "key" => "plan", "values" => ["enterprise"] },
        ],
      }
    end

    it "parses the hash into a context" do
      ctx = described_class.from_hash(hash)
      expect(ctx.type).to eq("org")
      expect(ctx.identifier).to eq("org-99")
      expect(ctx.name).to eq("Acme Corp")
    end

    it "parses attributes" do
      ctx = described_class.from_hash(hash)
      expect(ctx.attribute("plan").values).to eq(["enterprise"])
    end

    it "defaults type to user" do
      expect(described_class.from_hash({}).type).to eq("user")
    end

    it "accepts Symbol keys" do
      ctx = described_class.from_hash(type: "org", identifier: "org-1", name: "Acme")
      expect([ctx.type, ctx.identifier, ctx.name]).to eq(%w[org org-1 Acme])
    end

    it "parses attribute values given as wrapper hashes" do
      ctx = described_class.from_hash("attributes" => [{ "key" => "plan", "values" => [{ "value" => "pro" }] }])
      expect(ctx.attribute("plan").values).to eq(["pro"])
    end

    it "wraps a single attribute given outside an array" do
      ctx = described_class.from_hash("attributes" => { "key" => "plan", "values" => ["pro"] })
      expect(ctx.attribute("plan").values).to eq(["pro"])
    end

    it "skips attribute entries that are not hashes" do
      ctx = described_class.from_hash("attributes" => ["plan", { "key" => "tier", "values" => ["gold"] }])
      expect(ctx.attributes.map(&:key)).to eq(["tier"])
    end

    it "skips attributes with no key" do
      ctx = described_class.from_hash("attributes" => [{ "values" => ["pro"] }])
      expect(ctx.attributes).to be_empty
    end

    it "skips attributes that resolve to no values" do
      ctx = described_class.from_hash("attributes" => [{ "key" => "plan", "values" => [] }])
      expect(ctx.attributes).to be_empty
    end

    it "leaves attributes empty when absent" do
      expect(described_class.from_hash({}).attributes).to be_empty
    end
  end

  describe "#add_attribute" do
    it "adds an attribute" do
      ctx = described_class.new("user")
      attr = Zenmanage::Attribute.new("plan", ["pro"])
      ctx.add_attribute(attr)
      expect(ctx.attribute("plan")).to eq(attr)
    end
  end

  describe "#attribute?" do
    it "returns true when attribute exists" do
      ctx = described_class.new("user")
      ctx.add_attribute(Zenmanage::Attribute.new("plan", ["pro"]))
      expect(ctx.attribute?("plan")).to be(true)
    end

    it "returns false when attribute does not exist" do
      ctx = described_class.new("user")
      expect(ctx.attribute?("plan")).to be(false)
    end
  end

  describe "#to_h" do
    it "serializes to hash" do
      ctx = described_class.new("user", identifier: "u-1", name: "Alice")
      ctx.add_attribute(Zenmanage::Attribute.new("plan", ["pro"]))
      h = ctx.to_h
      expect(h["type"]).to eq("user")
      expect(h["identifier"]).to eq("u-1")
      expect(h["name"]).to eq("Alice")
      expect(h["attributes"]).to be_an(Array)
    end
  end

  describe "serialization by Rails" do
    it "returns to_h when as_json is called with options" do
      object = Zenmanage::Context.single("user", "u-1")
      expect(object.as_json({})).to eq(object.to_h)
    end
  end
end
