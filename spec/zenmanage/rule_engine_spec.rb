# frozen_string_literal: true

RSpec.describe Zenmanage::RuleEngine do
  subject(:engine) { described_class.new }

  def flag_with_rules(rules_data)
    flag_hash = {
      "version" => "1",
      "type" => "boolean",
      "key" => "test-flag",
      "name" => "Test Flag",
      "target" => {
        "version" => "1",
        "expiredAt" => nil,
        "publishedAt" => "2024-01-01T00:00:00Z",
        "scheduledAt" => nil,
        "value" => { "version" => "1", "value" => { "boolean" => false } },
      },
      "rules" => rules_data,
    }
    Zenmanage::Flag.from_hash(flag_hash)
  end

  def rule_hash(position:, comparer:, selector:, values:, selector_subtype: nil, result: true)
    {
      "version" => "1",
      "description" => "Test rule",
      "position" => position,
      "criteria" => [
        {
          "selector" => selector,
          "selectorSubtype" => selector_subtype,
          "comparer" => comparer,
          "values" => values.map { |v| { "identifier" => v, "type" => nil } },
        },
      ],
      "value" => { "version" => "1", "value" => { "boolean" => result } },
    }
  end

  # Like rule_hash, but each value is an [identifier, type] pair so the
  # context-type filtering can be exercised.
  def typed_rule_hash(comparer:, values:, selector: "context")
    {
      "version" => "1",
      "description" => "Typed rule",
      "position" => 1,
      "criteria" => [
        {
          "selector" => selector,
          "selectorSubtype" => nil,
          "comparer" => comparer,
          "values" => values.map { |identifier, type| { "identifier" => identifier, "type" => type } },
        },
      ],
      "value" => { "version" => "1", "value" => { "boolean" => true } },
    }
  end

  describe "#evaluate" do
    context "with context/segment selector" do
      let(:context) { Zenmanage::Context.new("user", identifier: "user-123", name: "Alice") }

      it "matches when identifier is in the values list" do
        rule = rule_hash(position: 1, selector: "context", comparer: "in",
                         values: %w[user-123 user-456])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
        expect(result["boolean"]).to be(true)
      end

      it "does not match when identifier is not in values" do
        rule = rule_hash(position: 1, selector: "segment", comparer: "equal",
                         values: ["other-user"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end

      it "returns nil when the context has no identifier" do
        rule = rule_hash(position: 1, selector: "context", comparer: "in", values: ["user-123"])
        result = engine.evaluate(flag_with_rules([rule]), Zenmanage::Context.new("user"))
        expect(result).to be_nil
      end

      # Condition values may be pinned to a context type; those that name a
      # different type are skipped rather than compared.
      it "ignores values pinned to another context type under 'in'" do
        rule = typed_rule_hash(comparer: "in", values: [%w[user-123 org]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "ignores values pinned to another context type under 'equal'" do
        rule = typed_rule_hash(comparer: "equal", values: [%w[user-123 org]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "matches values pinned to the context's own type" do
        rule = typed_rule_hash(comparer: "in", values: [%w[user-123 user]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "matches values with an empty type" do
        rule = typed_rule_hash(comparer: "equal", values: [["user-123", ""]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "compares only the applicable values when types are mixed" do
        rule = typed_rule_hash(comparer: "in", values: [%w[user-123 org], ["user-999", nil]])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end
    end

    context "with attribute selector" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("plan", %w[pro enterprise]))
        ctx
      end

      it "matches with 'equal' comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "equal", values: ["pro"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end

      it "matches with 'in' comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "in", values: %w[starter pro])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end

      it "does not match with 'not_equal' when value present" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_equal", values: ["pro"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end

      it "matches with 'not_in' when no value is in the list" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_in", values: %w[starter free])
        expect(engine.evaluate(flag_with_rules([rule]), context)).not_to be_nil
      end

      it "does not match with 'not_in' when a value is in the list" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_in", values: %w[starter pro])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match when the context lacks the attribute" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "country",
                         comparer: "equal", values: ["US"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match when the rule names no attribute" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: nil,
                         comparer: "equal", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match when the rule names an empty attribute" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "",
                         comparer: "equal", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      # A comparer this release doesn't know has no operator to apply.
      it "does not match on an unrecognised comparer" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "sounds_like", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match on a negated unrecognised comparer either" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "not_sounds_like", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end

      it "does not match on an unrecognised selector" do
        rule = rule_hash(position: 1, selector: "planet", selector_subtype: "plan",
                         comparer: "equal", values: ["pro"])
        expect(engine.evaluate(flag_with_rules([rule]), context)).to be_nil
      end
    end

    context "with contains comparer" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("email", ["alice@example.com"]))
        ctx
      end

      it "matches when attribute value contains the substring" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "email",
                         comparer: "contains", values: ["example.com"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end
    end

    context "with startswith comparer" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("plan", ["enterprise-plus"]))
        ctx
      end

      it "matches when attribute value starts with the prefix" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "startswith", values: ["enterprise"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end
    end

    context "with numeric comparers" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("age", ["25"]))
        ctx
      end

      it "matches gt when value > threshold" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "age",
                         comparer: "gt", values: ["18"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end

      it "does not match gt when value <= threshold" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "age",
                         comparer: "gt", values: ["30"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end

      it "matches gte when value >= threshold" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "age",
                         comparer: "gte", values: ["25"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).not_to be_nil
      end
    end

    context "with multiple rules" do
      let(:context) do
        ctx = Zenmanage::Context.new("user", identifier: "u-1")
        ctx.add_attribute(Zenmanage::Attribute.new("plan", ["pro"]))
        ctx
      end

      it "returns the first matching rule in position order" do
        rule1 = rule_hash(position: 2, selector: "attribute", selector_subtype: "plan",
                          comparer: "equal", values: ["pro"], result: false)
        rule2 = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                          comparer: "equal", values: ["pro"], result: true)
        result = engine.evaluate(flag_with_rules([rule1, rule2]), context)
        expect(result["boolean"]).to be(true) # position 1 wins
      end
    end

    context "with no matching rules" do
      let(:context) { Zenmanage::Context.new("user") }

      it "returns nil" do
        rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan",
                         comparer: "equal", values: ["pro"])
        result = engine.evaluate(flag_with_rules([rule]), context)
        expect(result).to be_nil
      end
    end
  end

  # The comparers as the API names them, with the API's answers.
  describe "API comparer semantics" do
    def match?(selector:, comparer:, values:, context:, selector_subtype: nil)
      rule = rule_hash(position: 1, selector: selector, selector_subtype: selector_subtype,
                       comparer: comparer, values: values)
      !engine.evaluate(flag_with_rules([rule]), context).nil?
    end

    def user(identifier: "user-1", attributes: {})
      Zenmanage::Context.new(
        "user",
        identifier: identifier,
        attributes: attributes.map { |key, values| Zenmanage::Attribute.new(key, values) },
      )
    end

    describe "an attribute the context doesn't carry" do
      %w[notequal notin notcontains notstartswith notendswith notregex isnull].each do |comparer|
        it "matches '#{comparer}'" do
          expect(match?(selector: "attribute", selector_subtype: "plan", comparer: comparer,
                        values: ["pro"], context: user)).to be(true)
        end
      end

      %w[equal in contains startswith endswith regex notnull gt gte lt lte].each do |comparer|
        it "doesn't match '#{comparer}'" do
          expect(match?(selector: "attribute", selector_subtype: "plan", comparer: comparer,
                        values: ["1"], context: user)).to be(false)
        end
      end
    end

    describe "attribute comparers" do
      let(:context) { user(attributes: { "tags" => %w[beta gamma], "age" => ["25"] }) }

      [
        ["tags", "equal", ["beta"], true],
        ["tags", "equal", %w[alpha beta], false],
        ["tags", "notequal", ["beta"], false],
        ["tags", "notequal", ["alpha"], true],
        ["tags", "contains", ["amm"], true],
        ["tags", "notcontains", ["amm"], false],
        ["tags", "notcontains", ["zzz"], true],
        ["tags", "startswith", ["be"], true],
        ["tags", "notstartswith", ["be"], false],
        ["tags", "endswith", ["ma"], true],
        ["tags", "notendswith", ["ma"], false],
        ["tags", "in", %w[alpha gamma], true],
        ["tags", "notin", ["alpha"], true],
        ["tags", "notin", %w[alpha gamma], false],
        ["tags", "regex", ["^bet"], true],
        ["tags", "regex", ["("], false],
        ["tags", "notregex", ["^bet"], false],
        ["tags", "equal", [""], false],
        ["tags", "notequal", [""], false],
        ["tags", "equal", [], false],
        ["tags", "isnull", [], false],
        ["tags", "notnull", [], true],
        ["tags", "gt", ["1"], false],
        ["age", "gt", ["24"], true],
        ["age", "gt", ["25"], false],
        ["age", "lt", ["26"], true],
        ["age", "lt", ["25"], false],
        ["age", "lte", ["25"], true],
        ["age", "lte", ["24"], false],
        ["age", "gte", ["not-a-number"], false],
        ["age", "Greater Than", ["1"], false],
      ].each do |attribute, comparer, values, expected|
        it "answers #{expected} for #{attribute} #{comparer} #{values.inspect}" do
          expect(match?(selector: "attribute", selector_subtype: attribute, comparer: comparer,
                        values: values, context: context)).to be(expected)
        end
      end

      %w[isnull is_null].each do |comparer|
        it "matches '#{comparer}' when every value is empty" do
          expect(match?(selector: "attribute", selector_subtype: "plan", comparer: comparer, values: [],
                        context: user(attributes: { "plan" => [""] }))).to be(true)
        end
      end

      %w[notnull not_null].each do |comparer|
        it "doesn't match '#{comparer}' when every value is empty" do
          expect(match?(selector: "attribute", selector_subtype: "plan", comparer: comparer, values: [],
                        context: user(attributes: { "plan" => [""] }))).to be(false)
        end
      end
    end

    %w[context segment].each do |selector|
      describe "the #{selector} selector" do
        [
          ["in", %w[user-1 user-2], false, true],
          ["in", %w[user-2 user-3], false, false],
          ["notin", %w[user-1 user-2], false, false],
          ["notin", %w[user-2 user-3], false, true],
          ["equal", %w[user-1], false, true],
          ["notequal", %w[user-1], false, false],
          ["notequal", %w[user-2], false, true],
        ].each do |comparer, values, _, expected|
          it "answers #{expected} for #{comparer} #{values.inspect}" do
            expect(match?(selector: selector, comparer: comparer, values: values, context: user)).to be(expected)
          end
        end

        it "matches 'notin' when the listed identifier belongs to another context type" do
          rule = typed_rule_hash(selector: selector, comparer: "notin", values: [%w[user-1 organization]])
          expect(engine.evaluate(flag_with_rules([rule]), user)).not_to be_nil
        end

        %w[isnull notnull].each do |comparer|
          it "doesn't match, or fail on, '#{comparer}'" do
            [%w[user-1], []].each do |values|
              expect(match?(selector: selector, comparer: comparer, values: values, context: user)).to be(false)
            end
          end
        end

        it "never matches a context without an identifier, even negated" do
          expect(match?(selector: selector, comparer: "notin", values: %w[user-2],
                        context: user(identifier: nil))).to be(false)
        end
      end
    end

    it "treats every segment member as a match under 'equal'" do
      expect(match?(selector: "segment", comparer: "equal", values: %w[user-9 user-1], context: user)).to be(true)
    end

    it "compares only the first context under 'equal'" do
      expect(match?(selector: "context", comparer: "equal", values: %w[user-9 user-1], context: user)).to be(false)
    end

    # Only `[]` is an empty segment. The same rule in every Zenmanage SDK.
    {
      "missing" => {},
      "null" => { "values" => nil },
      "a number" => { "values" => 7 },
      "a number entry" => { "values" => [7] },
      "an entry without an identifier" => { "values" => [{ "id" => "a" }] },
      "partly unreadable" => { "values" => [{ "identifier" => "someone-else", "type" => "user" }, nil] },
    }.each do |description, values|
      %w[equal in notequal notin].each do |comparer|
        it "matches nothing for '#{comparer}' when the segment's member list is #{description}" do
          rule = rule_hash(position: 1, selector: "segment", comparer: comparer, values: [])
          rule["criteria"][0].delete("values")
          rule["criteria"][0].merge!(values)

          expect(engine.evaluate(flag_with_rules([rule]), user)).to be_nil
        end
      end
    end

    it "reads a bare string as a one-member segment" do
      rule = rule_hash(position: 1, selector: "segment", comparer: "in", values: [])
      rule["criteria"][0]["values"] = "user-1"

      expect(engine.evaluate(flag_with_rules([rule]), user)).not_to be_nil
    end

    it "puts everyone outside an empty segment" do
      expect(match?(selector: "segment", comparer: "notin", values: [], context: user)).to be(true)
      expect(match?(selector: "segment", comparer: "in", values: [], context: user)).to be(false)
    end

    it "matches nobody when a context rule names no context" do
      expect(match?(selector: "context", comparer: "notin", values: [], context: user)).to be(false)
    end
  end

  # A file that lists the identifiers of its context and segment rules as digests. The engine
  # compares the digest of the context's identifier.
  describe "with hashed identifiers" do
    let(:salt)  { "0123456789abcdef0123456789abcdef" }
    let(:hash)  { Zenmanage::IdentifierHash.new("sha256", salt) }
    let(:alice) { Zenmanage::Context.new("user", identifier: "alice@example.com") }
    let(:bob)   { Zenmanage::Context.new("user", identifier: "bob@example.com") }

    def digest(identifier)
      hash.digest(identifier)
    end

    def served(rules, context, marker = hash)
      engine.evaluate(flag_with_rules(rules), context, marker)
    end

    def matches?(context, marker: hash, comparer: "in", selector: "context", values: nil, type: "user")
      values ||= [digest("alice@example.com")]
      rule = typed_rule_hash(selector: selector, comparer: comparer, values: values.map { |value| [value, type] })

      !served([rule], context, marker).nil?
    end

    %w[context segment].each do |selector|
      describe "the #{selector} selector" do
        %w[in equal].each do |comparer|
          it "matches '#{comparer}' for the digest of the context's identifier" do
            expect(matches?(alice, selector: selector, comparer: comparer)).to be(true)
            expect(matches?(bob, selector: selector, comparer: comparer)).to be(false)
          end
        end

        %w[notin notequal].each do |comparer|
          it "answers '#{comparer}' from the digest" do
            expect(matches?(alice, selector: selector, comparer: comparer)).to be(false)
            expect(matches?(bob, selector: selector, comparer: comparer)).to be(true)
          end
        end

        it "doesn't match the raw identifier when the file lists digests" do
          expect(matches?(alice, selector: selector, values: ["alice@example.com"])).to be(false)
        end

        it "still matches the raw identifier when the file has no marker" do
          expect(matches?(alice, selector: selector, marker: nil, values: ["alice@example.com"])).to be(true)
          expect(matches?(alice, selector: selector, marker: nil)).to be(false)
        end

        it "keeps matching exactly: no trimming, case folding or normalization" do
          [" alice@example.com", "alice@example.com ", "Alice@example.com"].each do |other|
            expect(matches?(Zenmanage::Context.new("user", identifier: other), selector: selector)).to be(false)
          end
        end

        it "still filters entries by their context type" do
          expect(matches?(alice, selector: selector, type: "organization")).to be(false)
          expect(matches?(alice, selector: selector, comparer: "notin", type: "organization")).to be(true)
        end

        it "matches an entry with no type for a context of any type" do
          rule = typed_rule_hash(selector: selector, comparer: "in", values: [[digest("alice@example.com"), nil]])
          team = Zenmanage::Context.new("team", identifier: "alice@example.com")

          expect(served([rule], team)).to eq("boolean" => true)
        end

        it "never hashes, or matches, a missing or empty identifier, even negated" do
          [nil, ""].each do |identifier|
            context = Zenmanage::Context.new("user", identifier: identifier)

            %w[in equal notin notequal].each do |comparer|
              expect(matches?(context, selector: selector, comparer: comparer, values: [digest("")])).to be(false)
            end
          end
        end

        it "leaves an identifier that isn't text as it is, so it can't equal a digest" do
          numeric = Zenmanage::Context.new("user", identifier: 123)

          expect(matches?(numeric, selector: selector, values: [digest("123")])).to be(false)
          expect(matches?(numeric, selector: selector, comparer: "notin", values: [digest("123")])).to be(true)
        end

        it "answers a comparer that needs the identifier itself with no match, negated or not" do
          %w[contains notcontains startswith notstartswith endswith notendswith regex notregex gt lt].each do |comparer|
            expect(matches?(alice, selector: selector, comparer: comparer, values: [digest("alice@example.com")]))
              .to be(false)
          end
        end

        [
          ["an unknown algorithm", Zenmanage::IdentifierHash.new("sha512", "0123456789abcdef0123456789abcdef")],
          ["no salt", Zenmanage::IdentifierHash.new("sha256", "")],
          ["a marker that isn't an object", Zenmanage::IdentifierHash.from_marker("sha256")],
        ].each do |description, unusable|
          it "matches nothing, even negated, with #{description}" do
            %w[in equal notin notequal].each do |comparer|
              expect(matches?(alice, selector: selector, comparer: comparer, marker: unusable)).to be(false)
              expect(matches?(bob, selector: selector, comparer: comparer, marker: unusable)).to be(false)
            end
          end

          it "matches nothing, not even an empty #{selector} list, with #{description}" do
            expect(matches?(alice, selector: selector, comparer: "notin", marker: unusable, values: [])).to be(false)
          end
        end
      end
    end

    it "matches every member of a segment, as it does for raw identifiers" do
      members = [digest("bob@example.com"), digest("alice@example.com")]

      expect(matches?(alice, selector: "segment", comparer: "equal", values: members)).to be(true)
    end

    it "puts everyone outside an empty segment, as it does for raw identifiers" do
      expect(matches?(alice, selector: "segment", comparer: "notin", values: [])).to be(true)
      expect(matches?(alice, selector: "segment", comparer: "in", values: [])).to be(false)
    end

    it "leaves attribute rules on their raw values" do
      rule = rule_hash(position: 1, selector: "attribute", selector_subtype: "plan", comparer: "equal", values: ["pro"])
      context = Zenmanage::Context.new("user", identifier: "alice@example.com",
                                               attributes: [Zenmanage::Attribute.new("plan", ["pro"])])

      expect(served([rule], context)).to eq("boolean" => true)
      expect(served([rule], context, Zenmanage::IdentifierHash.new("sha512", "x"))).to eq("boolean" => true)
    end
  end

  describe "rules that share a position" do
    it "keeps the order they arrived in" do
      context = Zenmanage::Context.new("user", identifier: "u-1")
      rules = Array.new(40) do |index|
        rule_hash(position: 0, selector: "context", comparer: "in", values: ["u-1"], result: index.zero?)
      end

      expect(engine.evaluate(flag_with_rules(rules), context)).to eq("boolean" => true)
    end
  end
end
