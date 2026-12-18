# frozen_string_literal: true

RSpec.describe Zenmanage::FlagManager do
  let(:token)   { "srv_test_token" }
  let(:api_url) { "https://api.zenmanage.com" }
  let(:cdn_url) { "https://cdn.example.com" }
  let(:cdn_path) { "/flags/test-token/rules.json" }
  let(:cache)   { Zenmanage::Cache::NullCache.new }
  let(:engine)  { Zenmanage::RuleEngine.new }

  let(:api_client) do
    Zenmanage::ApiClient.new(
      environment_token: token,
      api_endpoint: api_url,
    )
  end

  subject(:manager) do
    described_class.new(
      api_client: api_client,
      cache: cache,
      rule_engine: engine,
      cache_ttl: 3600,
    )
  end

  def stub_api_with(flags)
    stub_request(:get, "#{api_url}/v1/flag-json")
      .to_return(
        status: 200,
        body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json,
        headers: { "Content-Type" => "application/json" },
      )

    stub_request(:get, "#{cdn_url}#{cdn_path}")
      .to_return(
        status: 200,
        body: { "version" => "1", "flags" => flags }.to_json,
        headers: { "Content-Type" => "application/json" },
      )
  end

  describe "when the API rejects the rules request" do
    it "serves the default after one request" do
      stub_request(:get, "#{api_url}/v1/flag-json").to_return(status: 401)

      expect(manager.single("dark-mode", true).as_bool).to be(true)
      expect(a_request(:get, "#{api_url}/v1/flag-json")).to have_been_made.once
    end

    it "serves the default when the CDN rejects the rules file" do
      stub_api_with([])
      stub_request(:get, "#{cdn_url}#{cdn_path}").to_return(status: 403)

      expect(manager.single("dark-mode", true).as_bool).to be(true)
      expect(a_request(:get, "#{cdn_url}#{cdn_path}")).to have_been_made.once
    end
  end

  describe "with a flag entry it can't read" do
    let(:readable) { build_boolean_flag(key: "readable") }

    {
      "no target" => ->(flag) { flag.except("target") },
      "an empty target" => ->(flag) { flag.merge("target" => []) },
      "no type" => ->(flag) { flag.except("type") },
    }.each do |fault, change|
      context "with #{fault}" do
        before { stub_api_with([change.call(build_string_flag(key: "broken")), readable]) }

        it "serves the default from single" do
          flag = manager.single("broken", "unset")

          expect(flag.type).to eq("string")
          expect(flag.as_string).to eq("unset")
        end

        it "raises from single when there is no default" do
          expect { manager.single("broken") }.to raise_error(Zenmanage::EvaluationError, /Flag not found: broken/)
        end

        it "leaves it out of all and keeps the other flags" do
          expect(manager.all.map(&:key)).to eq(["readable"])
        end

        it "lists the collection's default in all" do
          defaults = Zenmanage::DefaultsCollection.from_hash("broken" => "unset")
          broken = manager.with_defaults(defaults).all.find { |flag| flag.key == "broken" }

          expect(broken.as_string).to eq("unset")
        end
      end
    end
  end

  describe "with a value the SDK can't read" do
    # CRC32B("test-salt:user-0") buckets at 34 (inside a 50% rollout), "user-2" at 98 (outside).
    let(:unreadable) { { "duration" => "PT5S" } }
    let(:inside)  { Zenmanage::Context.single("user", "user-0") }
    let(:outside) { Zenmanage::Context.single("user", "user-2") }

    def valued(value)
      { "version" => "1", "expiredAt" => nil, "publishedAt" => "2024-01-01T00:00:00Z", "scheduledAt" => nil,
        "value" => { "version" => "1", "value" => value } }
    end

    def rule(value, tier: "vip")
      { "version" => "1", "description" => "rule", "position" => 1,
        "criteria" => [{ "selector" => "attribute", "selectorSubtype" => "tier", "comparer" => "equal",
                         "values" => [{ "identifier" => tier, "type" => "static" }] }],
        "value" => { "version" => "1", "value" => value } }
    end

    def rollout(value, rules: [])
      { "target" => valued(value), "rules" => rules, "percentage" => 50, "salt" => "test-salt", "status" => "active" }
    end

    def context_with_tier(tier)
      Zenmanage::Context.new("user", identifier: "user-2").tap { |ctx| ctx.add_attribute(Zenmanage::Attribute.new("tier", [tier])) }
    end

    # A manager of its own each time, since the rules are loaded once per manager.
    def served(flag_data, context, default = "fallback")
      stub_api_with([flag_data, build_boolean_flag(key: "fine")])
      fresh = described_class.new(api_client: api_client, cache: cache, rule_engine: engine, cache_ttl: 3600)
      fresh.with_context(context).single("odd", default)
    end

    context "as the base value" do
      let(:flag) { build_string_flag(key: "odd").merge("target" => valued(unreadable)) }

      it "serves the default from single" do
        expect(served(flag, outside).as_string).to eq("fallback")
      end

      it "raises from single when there is no default" do
        stub_api_with([flag])

        expect { manager.single("odd") }.to raise_error(Zenmanage::EvaluationError, /Flag not found: odd/)
      end

      it "leaves the flag out of all and keeps the others" do
        stub_api_with([flag, build_boolean_flag(key: "fine")])

        expect(manager.all.map(&:key)).to eq(["fine"])
      end

      it "lists the collection's default in all" do
        stub_api_with([flag])
        defaults = Zenmanage::DefaultsCollection.from_hash("odd" => "from-defaults")

        expect(manager.with_defaults(defaults).all.map(&:as_string)).to eq(["from-defaults"])
      end

      it "still serves a readable value from a matching rule" do
        with_rule = flag.merge("rules" => [rule({ "string" => "from-rule" })])

        expect(served(with_rule, context_with_tier("vip")).as_string).to eq("from-rule")
        expect(served(with_rule, context_with_tier("free")).as_string).to eq("fallback")
      end

      it "still serves a readable rollout value inside the rollout" do
        with_rollout = flag.merge("rollout" => rollout({ "string" => "from-rollout" }))

        expect(served(with_rollout, inside).as_string).to eq("from-rollout")
        expect(served(with_rollout, outside).as_string).to eq("fallback")
      end
    end

    context "as the value of a rule that matches" do
      let(:flag) { build_string_flag(key: "odd", value: "base").merge("rules" => [rule(unreadable)]) }

      it "takes the flag out only for the context that matches" do
        expect(served(flag, context_with_tier("vip")).as_string).to eq("fallback")
        expect(served(flag, context_with_tier("free")).as_string).to eq("base")
      end

      it "leaves the flag out of all for the context that matches, and keeps it for another" do
        stub_api_with([flag])

        expect(manager.with_context(context_with_tier("vip")).all).to be_empty
        expect(manager.with_context(context_with_tier("free")).all.map(&:as_string)).to eq(["base"])
      end

      it "does not fall through to the rule after it" do
        later = flag.merge("rules" => [rule(unreadable), rule({ "string" => "second" }).merge("position" => 2)])

        expect(served(later, context_with_tier("vip")).as_string).to eq("fallback")
      end
    end

    context "as the rollout's value" do
      let(:flag) { build_string_flag(key: "odd", value: "base").merge("rollout" => rollout(unreadable)) }

      it "takes the flag out only inside the rollout" do
        expect(served(flag, inside).as_string).to eq("fallback")
        expect(served(flag, outside).as_string).to eq("base")
      end

      it "leaves the flag out of all inside the rollout, and keeps it outside" do
        stub_api_with([flag])

        expect(manager.with_context(inside).all).to be_empty
        expect(manager.with_context(outside).all.map(&:as_string)).to eq(["base"])
      end
    end

    context "as the value of a rule of the rollout" do
      let(:flag) do
        build_string_flag(key: "odd", value: "base")
          .merge("rollout" => rollout({ "string" => "from-rollout" }, rules: [rule(unreadable)]))
      end

      it "takes the flag out only for the context that is inside the rollout and matches it" do
        stub_api_with([flag])
        ctx = Zenmanage::Context.new("user", identifier: "user-0")
        ctx.add_attribute(Zenmanage::Attribute.new("tier", ["vip"]))

        expect(manager.with_context(ctx).single("odd", "fallback").as_string).to eq("fallback")
        expect(manager.with_context(outside).single("odd", "fallback").as_string).to eq("base")
      end
    end

    it "treats a value of another type as unreadable" do
      [{ "boolean" => true }, { "number" => 1 }].each do |value|
        flag = build_string_flag(key: "odd").merge("target" => valued(value))

        expect(served(flag, outside).as_string).to eq("fallback")
      end
    end

    it "keeps serving a json flag whose value is an object or an array" do
      [{ "a" => 1 }, [1]].each do |json|
        flag = build_json_flag(key: "odd", value: json)

        expect(served(flag, outside, {}).as_json).to eq(json)
      end
    end

    it "treats a json flag whose value is a bare scalar as missing" do
      [5, "text", true].each do |json|
        flag = build_json_flag(key: "odd", value: json)

        expect(served(flag, outside, { "fallback" => true }).as_json).to eq({ "fallback" => true })
      end
    end

    it "logs the flag key at debug level" do
      logger = instance_spy(Zenmanage::NullLogger)
      logging = described_class.new(api_client: api_client, cache: cache, rule_engine: engine, cache_ttl: 3600,
                                    logger: logger)
      stub_api_with([build_string_flag(key: "odd").merge("target" => valued(unreadable))])

      logging.with_context(outside).single("odd", "fallback")

      expect(logger).to have_received(:debug).with(/Flag 'odd'.*can't read/)
    end

    it "reports usage once for a flag that is served and once for one that is not" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/odd/usage").to_return(status: 200, body: "")
      unreadable_flag = build_string_flag(key: "odd").merge("target" => valued(unreadable))

      wait_for_background_threads { served(build_string_flag(key: "odd"), outside) }
      wait_for_background_threads { served(unreadable_flag, outside) }

      expect(usage_stub).to have_been_requested.times(2)
    end

    it "reports no usage when the flag is missing and there is no default" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/odd/usage").to_return(status: 200, body: "")
      stub_api_with([build_string_flag(key: "odd").merge("target" => valued(unreadable))])

      wait_for_background_threads { expect { manager.single("odd") }.to raise_error(Zenmanage::EvaluationError) }

      expect(usage_stub).not_to have_been_requested
    end
  end

  describe "with a flag whose only published value is in its rollout" do
    # CRC32B("test-salt:user-0") buckets at 34 (inside a 50% rollout), "user-2" at 98 (outside).
    let(:inside)  { Zenmanage::Context.single("user", "user-0") }
    let(:outside) { Zenmanage::Context.single("user", "user-2") }

    # Each lookup reports its usage from a background thread.
    before { stub_request(:post, "#{api_url}/v1/flags/new-flag/usage").to_return(status: 200, body: "") }

    def valued(value)
      { "version" => "1", "expiredAt" => nil, "publishedAt" => "2024-01-01T00:00:00Z", "scheduledAt" => nil,
        "value" => { "version" => "1", "value" => value } }
    end

    def rule(value, country: "US")
      { "version" => "1", "description" => "rule", "position" => 1,
        "criteria" => [{ "selector" => "attribute", "selectorSubtype" => "country", "comparer" => "equal",
                         "values" => [{ "identifier" => country, "type" => "static" }] }],
        "value" => { "version" => "1", "value" => value } }
    end

    def rollout(percentage: 50, rules: [])
      { "target" => valued({ "string" => "rollout" }), "rules" => rules, "percentage" => percentage,
        "salt" => "test-salt", "status" => "active" }
    end

    def rollout_only(target: [], **options)
      build_string_flag(key: "new-flag").merge("target" => target, "rollout" => rollout(**options))
    end

    def in_country(identifier, country)
      Zenmanage::Context.new("user", identifier: identifier)
                        .tap { |ctx| ctx.add_attribute(Zenmanage::Attribute.new("country", [country])) }
    end

    # A manager of its own each time, since the rules are loaded once per manager.
    def fresh(flags)
      stub_api_with(flags)
      described_class.new(api_client: api_client, cache: cache, rule_engine: engine, cache_ttl: 3600)
    end

    # What a rules file can hold for a flag with no value of its own.
    {
      "an empty list" => [],
      "an empty object" => {},
      "null" => nil,
      "no value" => { "version" => "1" },
      "an empty wrapper" => { "version" => "1", "value" => { "version" => "1", "value" => {} } },
    }.each do |form, target|
      context "when its own target is #{form}" do
        let(:flags) { [rollout_only(target: target), build_boolean_flag(key: "fine")] }

        it "serves the rollout value inside the rollout" do
          inside_manager = fresh(flags).with_context(inside)

          expect(inside_manager.single("new-flag", "fallback").as_string).to eq("rollout")
          expect(inside_manager.single("new-flag").as_string).to eq("rollout")
          expect(inside_manager.all.map(&:key)).to contain_exactly("new-flag", "fine")
        end

        it "serves the default outside the rollout" do
          outside_manager = fresh(flags).with_context(outside)

          expect(outside_manager.single("new-flag", "fallback").as_string).to eq("fallback")
          expect do
            outside_manager.single("new-flag")
          end.to raise_error(Zenmanage::EvaluationError, /Flag not found: new-flag/)
          expect(outside_manager.all.map(&:key)).to eq(["fine"])
        end
      end
    end

    it "serves the default to a context with no identifier" do
      anonymous = fresh([rollout_only, build_boolean_flag(key: "fine")])

      expect(anonymous.single("new-flag", "fallback").as_string).to eq("fallback")
      expect(anonymous.all.map(&:key)).to eq(["fine"])
    end

    it "keeps serving the other flags" do
      expect(fresh([rollout_only,
                    build_boolean_flag(key: "fine")]).with_context(outside).single("fine").as_bool).to be(true)
    end

    it "includes everyone with an identifier at 100% and nobody at 0%" do
      expect(fresh([rollout_only(percentage: 100)]).with_context(outside).all.map(&:key)).to eq(["new-flag"])
      expect(fresh([rollout_only(percentage: 0)]).with_context(inside).all).to be_empty
    end

    it "evaluates the rules of the rollout inside it" do
      flag = rollout_only(rules: [rule({ "string" => "rollout-us" })])

      expect(fresh([flag]).with_context(in_country("user-0", "US")).single("new-flag").as_string).to eq("rollout-us")
      expect(fresh([flag]).with_context(in_country("user-0", "CA")).single("new-flag").as_string).to eq("rollout")
    end

    it "does not evaluate rules of its own, which sit on a value it doesn't have" do
      flag = rollout_only.merge("rules" => [rule({ "string" => "base-rule" })])

      expect(fresh([flag]).with_context(in_country("user-2", "US")).single("new-flag",
                                                                           "fallback").as_string).to eq("fallback")
    end

    it "takes the flag out for a context served a rollout value it can't read" do
      flag = rollout_only
      flag["rollout"]["target"] = valued({ "duration" => "PT5S" })

      expect(fresh([flag]).with_context(inside).single("new-flag", "fallback").as_string).to eq("fallback")
      expect(fresh([flag]).with_context(inside).all).to be_empty
    end

    describe "with a base value and a rollout that has no value of its own" do
      let(:rules) { [rule({ "string" => "rollout-rule" })] }

      [[], {}, nil, "missing", { "version" => "1" }, { "value" => { "value" => {} } }].each do |target|
        it "ignores the rollout, rules and all, when its target is #{target.inspect}" do
          flag = build_string_flag(key: "new-flag", value: "base")
          flag["rollout"] = rollout(percentage: 100, rules: rules)
          target == "missing" ? flag["rollout"].delete("target") : flag["rollout"]["target"] = target

          manager = fresh([flag, build_boolean_flag(key: "fine")]).with_context(in_country("user-0", "US"))

          expect(manager.single("new-flag", "fallback").as_string).to eq("base")
          expect(manager.single("new-flag").as_string).to eq("base")
          expect(manager.all.map(&:key)).to eq(%w[new-flag fine])
        end
      end

      it "still takes the flag out for a context served a rollout value it can't read" do
        flag = build_string_flag(key: "new-flag", value: "base")
        flag["rollout"] = rollout(percentage: 100).merge("target" => valued({ "duration" => "PT5S" }))

        expect(fresh([flag]).with_context(inside).single("new-flag", "fallback").as_string).to eq("fallback")
        expect(fresh([flag]).with_context(inside).all).to be_empty
      end
    end

    it "still drops it when the rollout has no value either" do
      flag = rollout_only
      flag["rollout"]["target"] = []

      expect(fresh([flag, build_boolean_flag(key: "fine")]).with_context(inside).all.map(&:key)).to eq(["fine"])
    end

    it "reports usage for a served flag and none for a missing one with no default" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/new-flag/usage").to_return(status: 200, body: "")

      wait_for_background_threads { fresh([rollout_only]).with_context(inside).single("new-flag") }
      expect(usage_stub).to have_been_requested.once

      wait_for_background_threads do
        expect { fresh([rollout_only]).with_context(outside).single("new-flag") }.to raise_error(Zenmanage::EvaluationError)
      end
      expect(usage_stub).to have_been_requested.once
    end

    it "is read back from the cache the same way" do
      shared = Zenmanage::Cache::MemoryCache.new
      stub_api_with([rollout_only])
      build = -> { described_class.new(api_client: api_client, cache: shared, rule_engine: engine, cache_ttl: 3600) }

      expect(build.call.with_context(inside).single("new-flag").as_string).to eq("rollout")
      cached = build.call

      expect(cached.with_context(inside).single("new-flag").as_string).to eq("rollout")
      expect(cached.with_context(outside).single("new-flag", "fallback").as_string).to eq("fallback")
      expect(a_request(:get, "#{cdn_url}#{cdn_path}")).to have_been_made.once
    end
  end

  describe "#all" do
    it "returns all flags" do
      stub_api_with([
                      build_boolean_flag(key: "flag-a"),
                      build_string_flag(key: "flag-b"),
                    ])

      flags = manager.all
      expect(flags.map(&:key)).to contain_exactly("flag-a", "flag-b")
    end

    it "returns empty array when no flags" do
      stub_api_with([])
      expect(manager.all).to be_empty
    end
  end

  describe "#single" do
    context "when flag exists" do
      before { stub_api_with([build_boolean_flag(key: "dark-mode", enabled: true)]) }

      it "returns the flag" do
        flag = manager.single("dark-mode")
        expect(flag.key).to eq("dark-mode")
        expect(flag.enabled?).to be(true)
      end

      it "reports usage without a default value header when no default is available" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200, body: "")
        wait_for_background_threads { manager.single("dark-mode") }
        expect(usage_stub.with { |req| !req.headers.key?("X-ZEN-Default-Value") }).to have_been_requested
      end

      it "reports usage with the inline default value" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200, body: "")
        wait_for_background_threads { manager.single("dark-mode", false) }
        expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"dark-mode":false}' })).to have_been_requested
      end

      it "reports usage with the DefaultsCollection value" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200, body: "")
        defaults = Zenmanage::DefaultsCollection.from_hash("dark-mode" => false)
        wait_for_background_threads { manager.with_defaults(defaults).single("dark-mode") }
        expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"dark-mode":false}' })).to have_been_requested
      end

      it "prefers the inline default over the DefaultsCollection value" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200, body: "")
        defaults = Zenmanage::DefaultsCollection.from_hash("dark-mode" => false)
        wait_for_background_threads { manager.with_defaults(defaults).single("dark-mode", true) }
        expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"dark-mode":true}' })).to have_been_requested
      end

      it "ignores a DefaultsCollection entry for a different key" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200, body: "")
        defaults = Zenmanage::DefaultsCollection.from_hash("other-flag" => false)
        wait_for_background_threads { manager.with_defaults(defaults).single("dark-mode") }
        expect(usage_stub.with { |req| !req.headers.key?("X-ZEN-Default-Value") }).to have_been_requested
      end

      it "still returns the evaluated flag rather than the default" do
        stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200, body: "")
        defaults = Zenmanage::DefaultsCollection.from_hash("dark-mode" => false)
        flag = manager.with_defaults(defaults).single("dark-mode", false)
        expect(flag.version).to eq("1")
        expect(flag.enabled?).to be(true)
      end
    end

    context "when flag does not exist" do
      before { stub_api_with([]) }

      it "uses inline default" do
        flag = manager.single("missing", false)
        expect(flag.enabled?).to be(false)
      end

      it "uses DefaultsCollection" do
        defaults = Zenmanage::DefaultsCollection.from_hash("missing" => "fallback")
        m = manager.with_defaults(defaults)
        flag = m.single("missing")
        expect(flag.as_string).to eq("fallback")
      end

      it "raises EvaluationError with no default" do
        expect { manager.single("missing") }.to raise_error(Zenmanage::EvaluationError, /not found/)
      end

      it "reports usage with the inline default value" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/missing/usage").to_return(status: 200, body: "")
        wait_for_background_threads { manager.single("missing", true) }
        expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"missing":true}' })).to have_been_requested
      end

      it "reports usage with the DefaultsCollection value" do
        usage_stub = stub_request(:post, "#{api_url}/v1/flags/missing/usage").to_return(status: 200, body: "")
        defaults = Zenmanage::DefaultsCollection.from_hash("missing" => "fallback")
        wait_for_background_threads { manager.with_defaults(defaults).single("missing") }
        expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"missing":"fallback"}' })).to have_been_requested
      end
    end
  end

  describe "when the environment is totally unreachable (e.g. an invalid environment key)" do
    let(:logger) { instance_double(Logger, debug: nil, info: nil, warn: nil, error: nil) }

    subject(:manager) do
      described_class.new(
        api_client: api_client,
        cache: cache,
        rule_engine: engine,
        cache_ttl: 3600,
        logger: logger,
      )
    end

    before do
      stub_request(:get, "#{api_url}/v1/flag-json").to_return(status: 401, body: "Unauthorized")
    end

    describe "#single" do
      it "falls back to the inline default instead of raising" do
        flag = manager.single("dark-mode", false)
        expect(flag.enabled?).to be(false)
      end

      it "falls back to the DefaultsCollection value instead of raising" do
        defaults = Zenmanage::DefaultsCollection.from_hash("dark-mode" => true)
        flag = manager.with_defaults(defaults).single("dark-mode")
        expect(flag.enabled?).to be(true)
      end

      it "falls back to an inline JSON default typed as json, not stringified" do
        flag = manager.single("missing-config", { "fallback" => true })
        expect(flag.type).to eq("json")
        expect(flag.as_json).to eq("fallback" => true)
      end

      it "still raises EvaluationError when no default is available at all" do
        expect { manager.single("dark-mode") }.to raise_error(Zenmanage::EvaluationError, /not found/)
      end

      it "logs a warning instead of letting the fetch error propagate" do
        manager.single("dark-mode", false)
        expect(logger).to have_received(:warn).with(/Failed to load rules/).at_least(:once)
      end
    end

    describe "#all" do
      it "returns an empty array instead of raising" do
        expect(manager.all).to eq([])
      end
    end
  end

  describe "#with_context" do
    it "returns a new FlagManager" do
      ctx = Zenmanage::Context.single("user", "u-1")
      new_mgr = manager.with_context(ctx)
      expect(new_mgr).not_to equal(manager)
    end

    it "does not mutate the original manager" do
      stub_api_with([build_boolean_flag(key: "x")])
      ctx     = Zenmanage::Context.single("user", "u-1")
      new_mgr = manager.with_context(ctx)
      expect(new_mgr).not_to equal(manager)

      # Verify the original still works
      expect { manager.single("x") }.not_to raise_error
    end
  end

  describe "#with_defaults" do
    it "returns a new FlagManager" do
      defaults = Zenmanage::DefaultsCollection.new
      new_mgr  = manager.with_defaults(defaults)
      expect(new_mgr).not_to equal(manager)
    end
  end

  describe "#refresh_rules" do
    it "forces a reload from the API" do
      stub_api_with([build_boolean_flag(key: "alpha")])
      manager.all # prime
      manager.refresh_rules
      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json").twice
    end
  end

  describe "caching" do
    let(:memory_cache) { Zenmanage::Cache::MemoryCache.new }

    subject(:cached_manager) do
      described_class.new(
        api_client: api_client,
        cache: memory_cache,
        rule_engine: engine,
        cache_ttl: 3600,
      )
    end

    it "only hits the API once across multiple calls" do
      stub_api_with([build_boolean_flag(key: "x")])
      cached_manager.all
      cached_manager.all
      cached_manager.single("x")
      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json").once
    end
  end

  describe "context-based rule evaluation" do
    let(:flag_data) do
      {
        "version" => "1",
        "type" => "string",
        "key" => "checkout-layout",
        "name" => "Checkout Layout",
        "target" => {
          "version" => "1",
          "expiredAt" => nil,
          "publishedAt" => "2024-01-01T00:00:00Z",
          "scheduledAt" => nil,
          "value" => { "version" => "1", "value" => { "string" => "control" } },
        },
        "rules" => [
          {
            "version" => "1",
            "description" => "Show variant to VIP users",
            "position" => 1,
            "criteria" => [
              {
                "selector" => "attribute",
                "selectorSubtype" => "tier",
                "comparer" => "equal",
                "values" => [{ "identifier" => "vip", "type" => "static" }],
              },
            ],
            "value" => { "version" => "1", "value" => { "string" => "variant" } },
          },
        ],
      }
    end

    it "returns the default value for a plain context" do
      stub_api_with([flag_data])
      flag = manager.single("checkout-layout")
      expect(flag.as_string).to eq("control")
    end

    it "returns the rule value for a matching context" do
      stub_api_with([flag_data])
      ctx = Zenmanage::Context.new("user", identifier: "u-1")
      ctx.add_attribute(Zenmanage::Attribute.new("tier", ["vip"]))
      flag = manager.with_context(ctx).single("checkout-layout")
      expect(flag.as_string).to eq("variant")
    end
  end

  describe "percentage rollout evaluation" do
    # CRC32B("test-salt:user-0") buckets at 34 (in a 50% rollout);
    # CRC32B("test-salt:user-2") buckets at 98 (not in a 50% rollout).
    # See spec/zenmanage/rollout_bucket_spec.rb for the source of these vectors.
    let(:rollout_flag_data) do
      build_boolean_flag(key: "rollout-flag", enabled: false).merge(
        "rollout" => {
          "target" => {
            "version" => "1",
            "expiredAt" => nil,
            "publishedAt" => "2024-01-01T00:00:00Z",
            "scheduledAt" => nil,
            "value" => { "version" => "1", "value" => { "boolean" => true } },
          },
          "rules" => [],
          "percentage" => 50,
          "salt" => "test-salt",
          "status" => "active",
        },
      )
    end

    def rollout_at(percentage)
      rollout_flag_data.merge("rollout" => rollout_flag_data["rollout"].merge("percentage" => percentage))
    end

    it "includes everyone with an identifier when the percentage is above 100" do
      stub_api_with([rollout_at(150)])
      inside = manager.with_context(Zenmanage::Context.single("user", "user-2"))

      expect(inside.single("rollout-flag", false).as_bool).to be(true)
      expect(inside.all.first.as_bool).to be(true)
      expect(manager.single("rollout-flag", true).as_bool).to be(false)
    end

    it "includes nobody when the percentage is below 0" do
      stub_api_with([rollout_at(-50)])
      outside = manager.with_context(Zenmanage::Context.single("user", "user-0"))

      expect(outside.single("rollout-flag", true).as_bool).to be(false)
      expect(outside.all.first.as_bool).to be(false)
    end

    it "uses the rollout target for a context in the bucket" do
      stub_api_with([rollout_flag_data])
      ctx  = Zenmanage::Context.new("user", identifier: "user-0")
      flag = manager.with_context(ctx).single("rollout-flag")
      expect(flag.enabled?).to be(true)
    end

    it "uses the original target for a context outside the bucket" do
      stub_api_with([rollout_flag_data])
      ctx  = Zenmanage::Context.new("user", identifier: "user-2")
      flag = manager.with_context(ctx).single("rollout-flag")
      expect(flag.enabled?).to be(false)
    end
  end

  # A rules file that lists the identifiers of its context and segment rules as digests.
  describe "with hashed identifiers" do
    let(:salt) { "0123456789abcdef0123456789abcdef" }
    let(:marker) { { "algorithm" => "sha256", "salt" => salt } }
    let(:memory_cache) { Zenmanage::Cache::MemoryCache.new }
    let(:alice) { Zenmanage::Context.single("user", "alice@example.com") }
    let(:bob) { Zenmanage::Context.single("user", "bob@example.com") }

    # In a 50% rollout of the salt "test-salt", "user-11" is inside and "user-4" outside, but the digests of the two
    # would be the other way round.
    let(:inside)  { Zenmanage::Context.single("user", "user-11") }
    let(:outside) { Zenmanage::Context.single("user", "user-4") }

    def digest(identifier, with: salt)
      Zenmanage::IdentifierHash.new("sha256", with).digest(identifier)
    end

    def value(text)
      { "version" => "1", "expiredAt" => nil, "publishedAt" => "2024-01-01T00:00:00Z", "scheduledAt" => nil,
        "value" => { "version" => "1", "value" => { "string" => text } } }
    end

    def listed(selector, identifiers, comparer: "in")
      { "version" => "1", "description" => "rule", "position" => 1,
        "criteria" => [{ "selector" => selector, "selectorSubtype" => nil, "comparer" => comparer,
                         "values" => identifiers.map { |id| { "identifier" => id, "type" => "user" } } }],
        "value" => { "version" => "1", "value" => { "string" => "vip" } } }
    end

    def flag(rules: [], rollout: nil)
      build_string_flag(key: "plan", value: "base").merge("rules" => rules, "rollout" => rollout).compact
    end

    def rollout(rules: [])
      { "target" => value("rolled"), "rules" => rules, "percentage" => 50, "salt" => "test-salt", "status" => "active" }
    end

    def manager_for(flags, marker: self.marker)
      payload = { "version" => "1", "flags" => flags }
      payload["identifier_hash"] = marker unless marker.nil?
      stub_request(:get, "#{api_url}/v1/flag-json")
        .to_return(status: 200, body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json)
      stub_request(:get, "#{cdn_url}#{cdn_path}").to_return(status: 200, body: payload.to_json)

      described_class.new(api_client: api_client, cache: memory_cache, rule_engine: engine, cache_ttl: 3600)
    end

    def served(manager, context)
      manager.with_context(context).single("plan", "unset").as_string
    end

    %w[context segment].each do |selector|
      it "serves the value of a #{selector} rule that lists the digest of the context's identifier" do
        manager = manager_for([flag(rules: [listed(selector, [digest("alice@example.com")])])])

        expect(served(manager, alice)).to eq("vip")
        expect(served(manager, bob)).to eq("base")
      end

      it "serves no value from a #{selector} rule that lists raw identifiers under a marker" do
        manager = manager_for([flag(rules: [listed(selector, ["alice@example.com"])])])

        expect(served(manager, alice)).to eq("base")
      end

      it "serves the value of a #{selector} rule that lists raw identifiers when the file has no marker" do
        manager = manager_for([flag(rules: [listed(selector, ["alice@example.com"])])], marker: nil)

        expect(served(manager, alice)).to eq("vip")
        expect(served(manager, bob)).to eq("base")
      end
    end

    it "evaluates each rule against the file that came with it" do
      manager = manager_for([flag(rules: [listed("context", [digest("alice@example.com")])])])
      manager.single("plan")

      expect(manager.all.map(&:key)).to eq(["plan"])
      expect(served(manager, alice)).to eq("vip")
    end

    it "lists the flags of a file that lists digests, evaluated for the context" do
      manager = manager_for([flag(rules: [listed("context", [digest("alice@example.com")])])])

      expect(manager.with_context(alice).all.map(&:as_string)).to eq(["vip"])
      expect(manager.with_context(bob).all.map(&:as_string)).to eq(["base"])
    end

    it "buckets a rollout on the raw identifier of the context, not its digest" do
      by_digest = [inside, outside].map do |ctx|
        Zenmanage::RolloutBucket.in_bucket?("test-salt", digest(ctx.identifier), 50)
      end
      expect(by_digest).to eq([false, true])

      manager = manager_for([flag(rollout: rollout)])

      expect(served(manager, inside)).to eq("rolled")
      expect(served(manager, outside)).to eq("base")
    end

    it "matches the rules of a rollout by digest too" do
      vip = listed("context", [digest("user-11")])
      manager = manager_for([flag(rollout: rollout(rules: [vip]))])

      expect(served(manager, inside)).to eq("vip")
    end

    it "keeps a negated rule from matching a context with no identifier" do
      manager = manager_for([flag(rules: [listed("context", [digest("alice@example.com")], comparer: "notin")])])

      expect(served(manager, Zenmanage::Context.new("user"))).to eq("base")
      expect(served(manager, Zenmanage::Context.single("user", ""))).to eq("base")
      expect(served(manager, bob)).to eq("vip")
    end

    it "serves the base value with no context at all" do
      manager = manager_for([flag(rules: [listed("context", [digest("alice@example.com")], comparer: "notin")])])

      expect(manager.single("plan", "unset").as_string).to eq("base")
    end

    context "with a marker it can't use" do
      let(:marker) { { "algorithm" => "sha512", "salt" => salt } }

      it "matches no context or segment rule, negated ones included" do
        rules = [listed("context", [digest("alice@example.com")]),
                 listed("segment", [digest("bob@example.com")], comparer: "notin")]
        manager = manager_for([flag(rules: rules)])

        expect(served(manager, alice)).to eq("base")
        expect(served(manager, bob)).to eq("base")
      end

      it "still serves a rollout, which buckets on the raw identifier" do
        manager = manager_for([flag(rollout: rollout)])

        expect(served(manager, inside)).to eq("rolled")
        expect(served(manager, outside)).to eq("base")
      end

      it "matches the attribute rules as before" do
        attribute_rule = listed("attribute", ["pro"]).tap { |rule| rule["criteria"][0]["selectorSubtype"] = "plan" }
        manager = manager_for([flag(rules: [attribute_rule])])
        context = Zenmanage::Context.new(
          "user", identifier: "alice@example.com", attributes: [Zenmanage::Attribute.new("plan", ["pro"])]
        )

        expect(served(manager, context)).to eq("vip")
      end
    end

    context "when the rules come from the cache" do
      it "keeps the marker, so the digests are still matched" do
        flags = [flag(rules: [listed("context", [digest("alice@example.com")])])]
        manager_for(flags).single("plan") # fetches, and writes the file to the cache
        cached = described_class.new(api_client: api_client, cache: memory_cache, rule_engine: engine, cache_ttl: 3600)
        WebMock.reset!

        expect(served(cached, alice)).to eq("vip")
        expect(served(cached, bob)).to eq("base")
        expect(WebMock).not_to have_requested(:get, "#{api_url}/v1/flag-json")
      end

      it "doesn't read a cached file of an earlier release, which lists raw identifiers" do
        old = { "version" => "1", "flags" => [flag(rules: [listed("context", ["alice@example.com"])])] }
        memory_cache.set("zenmanage_rules", old.to_json, 3600)
        manager = manager_for([flag(rules: [listed("context", [digest("alice@example.com")])])])

        expect(served(manager, alice)).to eq("vip")
        expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json")
      end
    end
  end

  describe "loading rules from cache" do
    let(:memory_cache) { Zenmanage::Cache::MemoryCache.new }

    subject(:cached_manager) do
      described_class.new(
        api_client: api_client,
        cache: memory_cache,
        rule_engine: engine,
        cache_ttl: 3600,
      )
    end

    it "loads flags from a pre-populated cache without hitting the API" do
      memory_cache.set(described_class::CACHE_KEY,
                       { "version" => "1", "flags" => [build_boolean_flag(key: "cached-flag")] }.to_json, 3600)

      flags = cached_manager.all

      expect(flags.map(&:key)).to eq(["cached-flag"])
      expect(WebMock).not_to have_requested(:get, "#{api_url}/v1/flag-json")
    end

    it "falls back to the API when the cached JSON is malformed" do
      memory_cache.set(described_class::CACHE_KEY, "not-valid-json", 3600)
      stub_api_with([build_boolean_flag(key: "from-api")])

      flags = cached_manager.all

      expect(flags.map(&:key)).to eq(["from-api"])
      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json")
    end

    it "skips individual flags from the cache that fail to parse" do
      bad_flag  = build_boolean_flag(key: "bad-flag").merge("rules" => ["not-a-rule-hash"])
      good_flag = build_boolean_flag(key: "good-flag")
      memory_cache.set(described_class::CACHE_KEY, { "version" => "1", "flags" => [good_flag, bad_flag] }.to_json, 3600)

      flags = cached_manager.all

      expect(flags.map(&:key)).to eq(["good-flag"])
    end

    # Valid JSON of the wrong shape is as unusable as malformed JSON, and must
    # fall through to the API rather than leaving @flags unset.
    it "falls back to the API when the cached JSON is not an object" do
      memory_cache.set(described_class::CACHE_KEY, "[1, 2, 3]", 3600)
      stub_api_with([build_boolean_flag(key: "from-api")])

      expect(cached_manager.all.map(&:key)).to eq(["from-api"])
      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json")
    end

    it "falls back to the API when the cached object has no flags array" do
      memory_cache.set(described_class::CACHE_KEY, { "version" => "1", "flags" => "nope" }.to_json, 3600)
      stub_api_with([build_boolean_flag(key: "from-api")])

      expect(cached_manager.all.map(&:key)).to eq(["from-api"])
      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json")
    end

    it "treats an empty cached flags array as a usable cache" do
      memory_cache.set(described_class::CACHE_KEY, { "version" => "1", "flags" => [] }.to_json, 3600)

      expect(cached_manager.all).to eq([])
      expect(WebMock).not_to have_requested(:get, "#{api_url}/v1/flag-json")
    end
  end

  describe "loading rules from the API" do
    it "skips individual flags from the API response that fail to parse" do
      bad_flag  = build_boolean_flag(key: "bad-flag").merge("rules" => ["not-a-rule-hash"])
      good_flag = build_boolean_flag(key: "good-flag")
      stub_api_with([good_flag, bad_flag])

      expect(manager.all.map(&:key)).to eq(["good-flag"])
    end
  end

  describe "unknown flag types (e.g. a hypothetical future type this release predates)" do
    let(:logger) { instance_double(Logger, debug: nil, info: nil, warn: nil, error: nil) }

    subject(:manager) do
      described_class.new(
        api_client: api_client,
        cache: cache,
        rule_engine: engine,
        cache_ttl: 3600,
        logger: logger,
      )
    end

    let(:mixed_payload) do
      [
        build_boolean_flag(key: "flag-bool", enabled: true),
        build_string_flag(key: "flag-string", value: "control"),
        build_number_flag(key: "flag-number", value: 42),
        build_unknown_type_flag(key: "flag-unknown"),
      ]
    end

    it "still evaluates every other flag in the same payload correctly" do
      stub_api_with(mixed_payload)

      expect(manager.single("flag-bool").enabled?).to be(true)
      expect(manager.single("flag-string").as_string).to eq("control")
      expect(manager.single("flag-number").as_number).to eq(42)
    end

    it "does not raise when the payload is loaded" do
      stub_api_with(mixed_payload)

      expect { manager.all }.not_to raise_error
    end

    it "falls back to the inline default for the unknown-typed flag instead of returning its raw value" do
      stub_api_with(mixed_payload)

      flag = manager.single("flag-unknown", "fallback")
      expect(flag.as_string).to eq("fallback")
    end

    it "falls back to the DefaultsCollection value for the unknown-typed flag" do
      stub_api_with(mixed_payload)
      defaults = Zenmanage::DefaultsCollection.from_hash("flag-unknown" => "fallback")

      flag = manager.with_defaults(defaults).single("flag-unknown")
      expect(flag.as_string).to eq("fallback")
    end

    it "raises EvaluationError for the unknown-typed flag when no default is available, same as a missing flag" do
      stub_api_with(mixed_payload)

      expect { manager.single("flag-unknown") }.to raise_error(Zenmanage::EvaluationError, /not found/)
    end

    it "excludes the unknown-typed flag from #all while keeping the others" do
      stub_api_with(mixed_payload)

      expect(manager.all.map(&:key)).to contain_exactly("flag-bool", "flag-string", "flag-number")
    end

    it "logs a warning once instead of raising" do
      stub_api_with(mixed_payload)

      manager.all
      expect(logger).to have_received(:warn).with(/duration/).once
    end
  end

  describe "json flags" do
    let(:mixed_payload) do
      [
        build_boolean_flag(key: "flag-bool", enabled: true),
        build_json_flag(key: "flag-json", value: { "nested" => { "a" => 1, "b" => [2, 3] } }),
      ]
    end

    it "evaluates normally alongside other types" do
      stub_api_with(mixed_payload)

      flag = manager.single("flag-json")
      expect(flag.type).to eq("json")
      expect(flag.as_json).to eq("nested" => { "a" => 1, "b" => [2, 3] })
    end

    it "is included in #all" do
      stub_api_with(mixed_payload)

      flags = manager.all
      expect(flags.map(&:key)).to contain_exactly("flag-bool", "flag-json")
      expect(flags.find { |f| f.key == "flag-json" }.as_json).to eq("nested" => { "a" => 1, "b" => [2, 3] })
    end

    it "falls back to an inline Hash default typed as json, not stringified" do
      stub_api_with([])

      flag = manager.single("missing-config", { "fallback" => true })
      expect(flag.type).to eq("json")
      expect(flag.as_json).to eq("fallback" => true)
    end

    it "falls back to an inline Array default typed as json" do
      stub_api_with([])

      flag = manager.single("missing-list", [1, 2, 3])
      expect(flag.type).to eq("json")
      expect(flag.as_json).to eq([1, 2, 3])
    end

    it "falls back to a DefaultsCollection Hash default typed as json" do
      stub_api_with([])
      defaults = Zenmanage::DefaultsCollection.from_hash("missing-config" => { "fallback" => true })

      flag = manager.with_defaults(defaults).single("missing-config")
      expect(flag.type).to eq("json")
      expect(flag.as_json).to eq("fallback" => true)
    end
  end

  describe "numeric inline defaults" do
    before { stub_api_with([]) }

    it "builds a number-typed flag from an Integer default" do
      flag = manager.single("missing-number", 42)
      expect(flag.type).to eq("number")
      expect(flag.as_number).to eq(42)
    end

    it "builds a number-typed flag from a Float default" do
      flag = manager.single("missing-number", 4.2)
      expect(flag.type).to eq("number")
      expect(flag.as_number).to eq(4.2)
    end
  end

  describe "#all with a DefaultsCollection" do
    let(:defaults) { Zenmanage::DefaultsCollection.from_hash("flag-a" => false, "only-default" => "fallback") }

    it "adds defaults for keys the rules don't have, keeping the rules' value for the others" do
      stub_api_with([build_boolean_flag(key: "flag-a", enabled: true)])

      flags = manager.with_defaults(defaults).all

      expect(flags.map(&:key)).to eq(%w[flag-a only-default])
      expect(flags.first.enabled?).to be(true)
      expect(flags.last.as_string).to eq("fallback")
    end

    it "returns the defaults when the rules can't be loaded" do
      stub_request(:get, "#{api_url}/v1/flag-json").to_return(status: 401)

      expect(manager.with_defaults(defaults).all.map(&:key)).to eq(%w[flag-a only-default])
    end

    it "skips a nil default" do
      stub_api_with([])

      expect(manager.with_defaults(Zenmanage::DefaultsCollection.from_hash("nil-default" => nil)).all).to eq([])
    end
  end

  describe "a nil default" do
    it "counts as no default" do
      stub_api_with([])
      scoped = manager.with_defaults(Zenmanage::DefaultsCollection.from_hash("missing" => nil))

      expect { scoped.single("missing") }.to raise_error(Zenmanage::EvaluationError)
    end
  end

  describe "a symbol flag key" do
    it "finds the flag" do
      stub_api_with([build_boolean_flag(key: "dark-mode")])

      expect(manager.single(:"dark-mode").key).to eq("dark-mode")
    end
  end

  describe "the error for a missing flag after a failed load" do
    it "says why the rules failed to load" do
      stub_request(:get, "#{api_url}/v1/flag-json").to_return(status: 401)

      expect { manager.single("dark-mode") }
        .to raise_error(Zenmanage::EvaluationError, /rules failed to load: .*HTTP 401/)
    end
  end

  describe "sharing rules between scoped managers" do
    it "loads the rules once for every manager scoped from the same one" do
      stub_api_with([build_boolean_flag(key: "x")])

      3.times { |i| manager.with_context(Zenmanage::Context.single("user", "u-#{i}")).single("x") }
      manager.with_defaults(Zenmanage::DefaultsCollection.new).all

      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json").once
    end

    it "shows a refresh to managers scoped earlier" do
      stub_api_with([build_boolean_flag(key: "x", enabled: false)])
      scoped = manager.with_context(Zenmanage::Context.single("user", "u-1"))
      expect(scoped.single("x").enabled?).to be(false)

      stub_api_with([build_boolean_flag(key: "x", enabled: true)])
      manager.refresh_rules

      expect(scoped.single("x").enabled?).to be(true)
    end
  end

  describe "#report_usage" do
    it "sends a usage report" do
      usage = stub_request(:post, "#{api_url}/v1/flags/dark-mode/usage").to_return(status: 200)

      manager.report_usage("dark-mode").join

      expect(usage).to have_been_requested
    end
  end
end
