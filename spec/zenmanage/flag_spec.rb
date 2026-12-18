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

    [%w[string variant], ["number", 1], ["json", { "a" => 1 }]].each do |type, value|
      it "returns false for a #{type} flag, which can't be on or off" do
        flag = described_class.from_hash(flag_hash(type: type, value_key: type, value: value))
        expect(flag.enabled?).to be(false)
      end
    end
  end

  # The contract every Zenmanage SDK shares: an accessor reads its own value type and
  # answers with a safe zero value for the others, except as_bool, which is true for
  # every non-boolean flag.
  describe "cross-type coercion contract" do
    [
      # type,     value,        as_bool, as_string, as_number, as_json
      ["boolean", true,         true,    "",        0,         {}],
      ["boolean", false,        false,   "",        0,         {}],
      ["string",  "control",    true,    "control", 0,         {}],
      ["string",  "",           true,    "",        0,         {}],
      ["string",  "1500",       true,    "1500",    0,         {}],
      ["number",  1500,         true,    "",        1500,      {}],
      ["number",  0,            true,    "",        0,         {}],
      ["number",  2.5,          true,    "",        2.5,       {}],
      ["json",    { "a" => 1 }, true,    "",        0,         { "a" => 1 }],
      ["json",    [],           true,    "",        0,         []],
    ].each do |type, value, *expected|
      it "holds for a #{type} flag valued #{value.inspect}" do
        flag = described_class.from_hash(flag_hash(type: type, value_key: type, value: value))
        expect([flag.as_bool, flag.as_string, flag.as_number, flag.as_json]).to eq(expected)
      end
    end
  end

  describe "serialization by Rails" do
    it "returns the flag's data when a serializer passes options to as_json" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.as_json({})).to eq(flag.to_h)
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

    it "returns an empty string for a boolean flag" do
      flag = described_class.from_hash(flag_hash(type: "boolean", value_key: "boolean", value: true))
      expect(flag.as_string).to eq("")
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

    it "returns 0 for a string flag, even one that looks numeric" do
      flag = described_class.from_hash(flag_hash(type: "string", value_key: "string", value: "3.14"))
      expect(flag.as_number).to eq(0)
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

  describe "#readable_value?" do
    def flag_with_value(type, raw)
      target = Zenmanage::Target.new(value: Zenmanage::RuleValue.new("1", raw))
      described_class.new(version: "1", type: type, key: "k", name: "K", target: target)
    end

    {
      "boolean" => [{ "boolean" => true }, { "boolean" => false }],
      "string" => [{ "string" => "x" }, { "string" => "" }],
      "number" => [{ "number" => 1 }, { "number" => 0 }, { "number" => 1.5 }],
      "json" => [{ "json" => { "a" => 1 } }, { "json" => [] }, { "json" => {} }],
    }.each do |type, values|
      values.each do |raw|
        it "is true for a #{type} flag whose value is #{raw.inspect}" do
          expect(flag_with_value(type, raw).readable_value?).to be(true)
        end
      end
    end

    [
      ["string", { "duration" => "PT5S" }],
      ["boolean", { "duration" => "PT5S" }],
      ["number", { "duration" => "PT5S" }],
      ["json", { "duration" => "PT5S" }],
      ["string", { "number" => 1 }],
      ["string", { "string" => 7 }],
      ["boolean", { "boolean" => "true" }],
      ["number", { "number" => "1" }],
      ["json", { "string" => "x" }],
      ["string", {}],
      ["json", { "json" => nil }],
      ["json", { "json" => 5 }],
      ["json", { "json" => "text" }],
      ["json", { "json" => true }],
    ].each do |type, raw|
      it "is false for a #{type} flag whose value is #{raw.inspect}" do
        expect(flag_with_value(type, raw).readable_value?).to be(false)
      end
    end

    it "is true for a value that isn't wrapped at all" do
      expect(flag_with_value("string", "plain").readable_value?).to be(true)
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

  describe ".from_hash with an entry it can't read" do
    let(:data) { flag_hash(type: "string", value_key: "string", value: "variant-a") }
    let(:rollout) { { "target" => data["target"], "percentage" => 50, "salt" => "s" } }

    def expect_unreadable(payload, message)
      expect { described_class.from_hash(payload) }.to raise_error(ArgumentError, message)
    end

    it "rejects a flag with no type" do
      expect_unreadable(data.except("type"), /Unsupported flag type nil for flag test-flag/)
    end

    it "rejects a flag with no target" do
      expect_unreadable(data.except("target"), "No value for flag test-flag")
    end

    it "rejects the empty target the API sends for a flag with no published value" do
      expect_unreadable(data.merge("target" => []), "No value for flag test-flag")
    end

    it "rejects a target with no value" do
      expect_unreadable(data.merge("target" => { "version" => "1" }), "No value for flag test-flag")
      expect_unreadable(data.merge("target" => { "value" => { "version" => "1" } }), "No value for flag test-flag")
    end

    it "rejects a wrapper that is empty or holds only nil" do
      [{}, { "boolean" => nil }, { "string" => nil, "number" => nil }].each do |wrapper|
        expect_unreadable(data.merge("target" => { "value" => { "value" => wrapper } }), "No value for flag test-flag")
      end
    end

    it "keeps a flag with no value of its own when its rollout has one" do
      [[], {}, nil, { "version" => "1" }, { "value" => { "value" => {} } }].each do |target|
        flag = described_class.from_hash(data.merge("target" => target, "rollout" => rollout))

        expect(flag.target).to be_nil
        expect(flag.rollout.target.value.value).to eq({ "string" => "variant-a" })
        expect(flag.readable_value?).to be(false)
      end
    end

    it "still rejects an empty target when the rollout is not an object" do
      expect_unreadable(data.merge("target" => [], "rollout" => "active"), "No value for flag test-flag")
    end

    it "rejects an empty target whose rollout has no value either" do
      expect_unreadable(data.merge("target" => [], "rollout" => rollout.merge("target" => [])),
                        "No value for flag test-flag")
      expect_unreadable(data.merge("target" => [], "rollout" => rollout.except("target")),
                        "No value for flag test-flag")
    end

    it "writes a flag with no value of its own back as an empty target" do
      flag = described_class.from_hash(data.merge("target" => [], "rollout" => rollout))

      expect(flag.to_h["target"]).to eq({})
      expect(described_class.from_hash(flag.to_h).target).to be_nil
    end

    it "ignores a rollout whose target has no value" do
      [rollout.except("target"), rollout.merge("target" => []), rollout.merge("target" => {}),
       rollout.merge("target" => { "value" => { "value" => {} } })].each do |valueless|
        flag = described_class.from_hash(data.merge("rollout" => valueless))

        expect(flag.rollout).to be_nil
        expect(flag.target.value.value).to eq(data["target"]["value"]["value"])
      end
    end

    it "does not ignore a rollout whose value is there but malformed" do
      ["unexpected", ["unexpected"], { "value" => "unexpected" }, { "value" => ["unexpected"] }].each do |target|
        expect_unreadable(data.merge("rollout" => rollout.merge("target" => target)), "No value for flag test-flag")
      end
    end

    it "keeps a rollout whose value it can't read" do
      [{ "duration" => "PT5S" }, ["unexpected"]].each do |wrapper|
        unreadable = rollout.merge("target" => { "value" => { "value" => wrapper } })

        expect(described_class.from_hash(data.merge("rollout" => unreadable)).rollout).not_to be_nil
      end
    end

    it "keeps a value that is false, zero or empty" do
      { "boolean" => false, "number" => 0, "string" => "" }.each do |type, value|
        flag = described_class.from_hash(flag_hash(type: type, value_key: type, value: value))
        expect(flag.value).to eq(value)
      end
      unwrapped = data.merge("target" => { "value" => { "value" => false } })
      expect(described_class.from_hash(unwrapped).as_bool).to be(false)
    end

    it "reads a payload with symbol keys" do
      payload = { type: "string", key: "symbols", target: { value: { value: { "string" => "yes" } } } }
      expect(described_class.from_hash(payload).as_string).to eq("yes")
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

    it "as_string stays empty for a recognised wrapper of another type" do
      expect(flag_with_raw("number" => 3).as_string).to eq("")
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
