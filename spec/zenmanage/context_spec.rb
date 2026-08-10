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
        "type"       => "org",
        "identifier" => "org-99",
        "name"       => "Acme Corp",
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
end
