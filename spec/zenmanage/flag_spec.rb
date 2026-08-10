# frozen_string_literal: true

RSpec.describe Zenmanage::Flag do
  def flag_hash(type:, value_key:, value:)
    {
      "version" => "1",
      "type"    => type,
      "key"     => "test-flag",
      "name"    => "Test Flag",
      "target"  => {
        "version"     => "1",
        "expiredAt"   => nil,
        "publishedAt" => "2024-01-01T00:00:00Z",
        "scheduledAt" => nil,
        "value"       => { "version" => "1", "value" => { value_key => value } },
      },
      "rules" => [],
    }
  end

  describe ".from_hash" do
    it "parses a boolean flag" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.type).to eq("boolean")
      expect(flag.key).to eq("test-flag")
    end

    it "parses a string flag" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "variant-b"))
      expect(flag.type).to eq("string")
    end

    it "parses a number flag" do
      flag = described_class.from_hash(flag_hash(type: "number", value_key: "number", value: 99))
      expect(flag.type).to eq("number")
    end
  end

  describe "#enabled?" do
    it "returns true for a boolean true flag" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.enabled?).to be(true)
    end

    it "returns false for a boolean false flag" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: false))
      expect(flag.enabled?).to be(false)
    end

    it "returns true for any non-empty string value" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "variant"))
      expect(flag.enabled?).to be(true)
    end

    it "returns false for empty string" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: ""))
      expect(flag.enabled?).to be(false)
    end

    it "returns true for non-zero number" do
      flag = described_class.from_hash(flag_hash(type: "number", value_key: "number", value: 1))
      expect(flag.enabled?).to be(true)
    end

    it "returns false for zero" do
      flag = described_class.from_hash(flag_hash(type: "number", value_key: "number", value: 0))
      expect(flag.enabled?).to be(false)
    end
  end

  describe "#as_bool" do
    it "returns the boolean value" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.as_bool).to be(true)
    end

    it "casts string 'true' to true" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "true"))
      expect(flag.as_bool).to be(true)
    end
  end

  describe "#as_string" do
    it "returns the string value" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "variant-a"))
      expect(flag.as_string).to eq("variant-a")
    end

    it "casts boolean true to 'true'" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.as_string).to eq("true")
    end
  end

  describe "#as_number" do
    it "returns the numeric value" do
      flag = described_class.from_hash(flag_hash(type: "number", value_key: "number", value: 42))
      expect(flag.as_number).to eq(42)
    end

    it "casts string to number" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "3.14"))
      expect(flag.as_number).to eq(3.14)
    end
  end

  describe "#value" do
    it "returns the raw underlying value" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.value).to be(true)
    end
  end

  describe "#to_h" do
    it "round-trips via to_h and from_hash" do
      original = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: false))
      copy     = described_class.from_hash(original.to_h)
      expect(copy.key).to eq(original.key)
      expect(copy.enabled?).to eq(original.enabled?)
    end
  end
end
