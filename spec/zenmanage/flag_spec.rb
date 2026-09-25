# frozen_string_literal: true

RSpec.describe Zenmanage::Flag do
  def flag_hash(type:, value_key:, value:)
    {
      "version" => "1",
      "type" => type,
      "key" => "test-flag",
      "name" => "Test Flag",
      "target" => {
        "version" => "1",
        "expiredAt" => nil,
        "publishedAt" => "2024-01-01T00:00:00Z",
        "scheduledAt" => nil,
        "value" => { "version" => "1", "value" => { value_key => value } },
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

    it "parses a json flag" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: { "a" => 1 }))
      expect(flag.type).to eq("json")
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

    it "returns true for a json flag regardless of its contents" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: { "a" => 1 }))
      expect(flag.as_bool).to be(true)
    end

    it "returns true for a json flag with an empty object value" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: {}))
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

    it "returns an empty string for a json flag" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: { "a" => 1 }))
      expect(flag.as_string).to eq("")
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

    it "returns 0 for a json flag" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: { "a" => 1 }))
      expect(flag.as_number).to eq(0)
    end
  end

  describe "#as_json" do
    it "returns the decoded value for a json flag whose value is an object" do
      flag = described_class.from_hash(
        flag_hash(type: "json", value_key: "json", value: { "theme" => "dark", "limits" => [1, 2, 3] }),
      )
      expect(flag.as_json).to eq("theme" => "dark", "limits" => [1, 2, 3])
    end

    it "returns the decoded value for a json flag whose value is an array" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: [1, 2, 3]))
      expect(flag.as_json).to eq([1, 2, 3])
    end

    it "returns an empty Hash for a boolean flag" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.as_json).to eq({})
    end

    it "returns an empty Hash for a string flag" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "hello"))
      expect(flag.as_json).to eq({})
    end

    it "returns an empty Hash for a number flag" do
      flag = described_class.from_hash(flag_hash(type: "number", value_key: "number", value: 42))
      expect(flag.as_json).to eq({})
    end

    it "returns an empty Hash when the json value is a bare scalar instead of an object/array" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: "not-an-object-or-array"))
      expect(flag.as_json).to eq({})
    end
  end

  describe "#value" do
    it "returns the raw underlying value" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.value).to be(true)
    end

    it "returns the decoded json value for a json flag" do
      flag = described_class.from_hash(flag_hash(type: "json", value_key: "json", value: { "a" => 1 }))
      expect(flag.value).to eq("a" => 1)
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

  describe "#to_s" do
    it "returns the flag key" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.to_s).to eq("test-flag")
    end
  end

  # Builds a Flag with an arbitrary raw target value, bypassing from_hash's
  # {type => value} wrapping, to exercise the non-Hash coercion branches.
  def flag_with_raw(raw)
    target = Zenmanage::Target.new(value: Zenmanage::RuleValue.new("1", raw))
    described_class.new(version: "1", type: "boolean", key: "raw-flag", name: "Raw", target: target)
  end

  describe "coercion fallbacks for an unrecognized Hash value" do
    it "as_bool falls back to a non-empty string" do
      flag = flag_with_raw("other" => "text")
      expect(flag.as_bool).to be(true)
    end

    it "as_bool falls back to an empty string" do
      flag = flag_with_raw("other" => "")
      expect(flag.as_bool).to be(false)
    end

    it "as_bool falls back to a non-zero number" do
      flag = flag_with_raw("other" => 5)
      expect(flag.as_bool).to be(true)
    end

    it "as_bool falls back to zero" do
      flag = flag_with_raw("other" => 0)
      expect(flag.as_bool).to be(false)
    end

    it "as_bool falls back to a plain boolean coercion" do
      flag = flag_with_raw("other" => true)
      expect(flag.as_bool).to be(true)
    end

    it "as_string falls back to the first value" do
      flag = flag_with_raw("other" => "abc")
      expect(flag.as_string).to eq("abc")
    end

    it "as_number falls back to the boolean value when present" do
      flag = flag_with_raw("boolean" => true)
      expect(flag.as_number).to eq(1)
    end

    it "as_number falls back to the first numeric value" do
      flag = flag_with_raw("other" => 7)
      expect(flag.as_number).to eq(7)
    end

    it "value falls back to the string value" do
      flag = flag_with_raw("string" => "variant")
      expect(flag.value).to eq("variant")
    end

    it "value falls back to the number value" do
      flag = flag_with_raw("number" => 3)
      expect(flag.value).to eq(3)
    end

    it "value falls back to the first value for unrecognized keys" do
      flag = flag_with_raw("other" => "z")
      expect(flag.value).to eq("z")
    end

    it "as_json falls back to an empty Hash for an unrecognized key" do
      flag = flag_with_raw("other" => { "a" => 1 })
      expect(flag.as_json).to eq({})
    end
  end

  describe "coercion for a non-Hash raw value" do
    it "as_bool treats a non-empty string as true" do
      expect(flag_with_raw("plain").as_bool).to be(true)
    end

    it "as_bool treats an empty string as false" do
      expect(flag_with_raw("").as_bool).to be(false)
    end

    it "as_bool treats zero as false" do
      expect(flag_with_raw(0).as_bool).to be(false)
    end

    it "as_bool treats a non-zero number as true" do
      expect(flag_with_raw(1).as_bool).to be(true)
    end

    it "as_bool coerces any other raw value" do
      expect(flag_with_raw(true).as_bool).to be(true)
    end

    it "as_string stringifies a non-Hash raw value" do
      expect(flag_with_raw(42).as_string).to eq("42")
    end

    it "as_number returns a numeric raw value directly" do
      expect(flag_with_raw(42).as_number).to eq(42)
    end

    it "as_number coerces a non-numeric raw value" do
      expect(flag_with_raw("3.5").as_number).to eq(3.5)
    end

    it "as_json returns an empty Hash for a non-Hash raw value" do
      expect(flag_with_raw("plain").as_json).to eq({})
    end
  end
end
