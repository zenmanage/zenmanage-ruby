# frozen_string_literal: true

RSpec.describe Zenmanage::DefaultsCollection do
  subject(:collection) { described_class.new }

  describe "#set and #get" do
    it "stores and retrieves a value" do
      collection.set("my-flag", true)
      expect(collection.get("my-flag")).to be(true)
    end

    it "returns nil for missing keys" do
      expect(collection.get("unknown")).to be_nil
    end
  end

  describe "#has?" do
    it "returns true when key is present" do
      collection.set("flag", "value")
      expect(collection.has?("flag")).to be(true)
    end

    it "returns false when key is absent" do
      expect(collection.has?("absent")).to be(false)
    end
  end

  describe "#all" do
    it "returns all defaults as a hash" do
      collection.set("a", 1)
      collection.set("b", "two")
      expect(collection.all).to eq("a" => 1, "b" => "two")
    end
  end

  describe ".from_hash" do
    it "creates a collection from a hash" do
      coll = described_class.from_hash("flag-1" => true, "flag-2" => "variant")
      expect(coll.get("flag-1")).to be(true)
      expect(coll.get("flag-2")).to eq("variant")
    end
  end

  describe "#to_h" do
    it "serializes to hash" do
      collection.set("x", 42)
      expect(collection.to_h).to eq("x" => 42)
    end
  end

  describe "serialization by Rails" do
    it "returns to_h when as_json is called with options" do
      object = Zenmanage::DefaultsCollection.from_hash("a" => 1)
      expect(object.as_json({})).to eq(object.to_h)
    end
  end
end
