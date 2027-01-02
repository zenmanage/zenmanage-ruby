# frozen_string_literal: true

RSpec.describe Zenmanage::RuleStore do
  let(:logger) { instance_double(Logger, debug: nil, info: nil, warn: nil, error: nil) }
  let(:cache) { Zenmanage::Cache::MemoryCache.new }
  let(:api_client) { instance_double(Zenmanage::ApiClient) }
  let(:ttl) { 60 }

  subject(:store) { described_class.new(api_client: api_client, cache: cache, cache_ttl: ttl, logger: logger) }

  # A controllable monotonic clock, shared by the store and the memory cache.
  before do
    @now = 1_000.0
    allow(Process).to receive(:clock_gettime).and_call_original
    allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { @now }
  end

  def advance(seconds)
    @now += seconds
  end

  def rules(*keys)
    { "version" => "1", "flags" => keys.map { |key| build_boolean_flag(key: key) } }
  end

  it "keeps the rules until the TTL passes, then reloads them" do
    allow(api_client).to receive(:get_rules).and_return(rules("first"), rules("second"))

    expect(store.flags.keys).to eq(["first"])
    advance(ttl - 1)
    expect(store.flags.keys).to eq(["first"])
    advance(2)
    expect(store.flags.keys).to eq(["second"])
    expect(api_client).to have_received(:get_rules).twice
  end

  it "reloads from a cache another process refreshed instead of calling the API" do
    allow(api_client).to receive(:get_rules).and_return(rules("first"))
    store.flags
    advance(ttl + 1)
    cache.set(described_class::CACHE_KEY, JSON.generate(rules("from-cache")), ttl)

    expect(store.flags.keys).to eq(["from-cache"])
    expect(api_client).to have_received(:get_rules).once
  end

  it "uses cached rules only for what's left of their TTL" do
    allow(api_client).to receive(:get_rules).and_return(rules("from-api"))
    cached = rules("from-cache").merge(described_class::EXPIRES_AT_FIELD => Time.now.to_f + 10)
    cache.set(described_class::CACHE_KEY, JSON.generate(cached), ttl)

    expect(store.flags.keys).to eq(["from-cache"])
    advance(11)
    cache.delete(described_class::CACHE_KEY)
    expect(store.flags.keys).to eq(["from-api"])
  end

  it "ignores cached rules whose TTL has passed, even if the cache still returns them" do
    allow(api_client).to receive(:get_rules).and_return(rules("from-api"))
    stale = rules("stale").merge(described_class::EXPIRES_AT_FIELD => Time.now.to_f - 1)
    cache.set(described_class::CACHE_KEY, JSON.generate(stale), ttl)

    expect(store.flags.keys).to eq(["from-api"])
  end

  it "records when the rules it caches expire" do
    allow(api_client).to receive(:get_rules).and_return(rules("first"))

    store.flags

    entry = JSON.parse(cache.get(described_class::CACHE_KEY))
    expect(entry[described_class::EXPIRES_AT_FIELD]).to be_within(5).of(Time.now.to_f + ttl)
  end

  context "with a TTL of zero" do
    let(:ttl) { 0 }

    it "reloads on every read" do
      allow(api_client).to receive(:get_rules).and_return(rules("first"), rules("second"))
      store.flags
      advance(0.001)

      expect(store.flags.keys).to eq(["second"])
    end
  end

  context "when a reload fails" do
    before do
      calls = 0
      allow(api_client).to receive(:get_rules) do
        calls += 1
        raise Zenmanage::FetchRulesError, "down" if calls == 2

        rules(calls == 1 ? "first" : "recovered")
      end
    end

    let(:ttl) { 600 }

    it "keeps the rules it has and retries after the retry delay, not on every read" do
      store.flags
      advance(ttl + 1)

      expect(store.flags.keys).to eq(["first"])
      expect(store.last_error.message).to eq("down")
      advance(described_class::RELOAD_RETRY_SECONDS - 1)
      expect(store.flags.keys).to eq(["first"])
      expect(api_client).to have_received(:get_rules).twice

      advance(2)
      expect(store.flags.keys).to eq(["recovered"])
      expect(store.last_error).to be_nil
    end
  end

  context "when the first load fails" do
    before { allow(api_client).to receive(:get_rules).and_raise(Zenmanage::FetchRulesError, "down") }

    it "serves nothing and doesn't call the API again until the retry delay passes" do
      3.times { expect(store.flags).to be_empty }
      expect(api_client).to have_received(:get_rules).once

      advance(described_class::RELOAD_RETRY_SECONDS)
      store.flags
      expect(api_client).to have_received(:get_rules).twice
    end

    context "with a TTL shorter than the retry delay" do
      let(:ttl) { 5 }

      it "retries after the TTL" do
        store.flags
        advance(5)
        store.flags

        expect(api_client).to have_received(:get_rules).twice
      end
    end
  end

  describe "#refresh!" do
    it "raises when the API can't be reached and keeps the current rules" do
      allow(api_client).to receive(:get_rules).and_return(rules("first"))
      store.flags
      allow(api_client).to receive(:get_rules).and_raise(Zenmanage::FetchRulesError, "down")

      expect { store.refresh! }.to raise_error(Zenmanage::FetchRulesError)
      expect(store.flags.keys).to eq(["first"])
    end

    it "waits for the retry delay before a reload tries again" do
      allow(api_client).to receive(:get_rules).and_raise(Zenmanage::FetchRulesError, "down")

      expect { store.refresh! }.to raise_error(Zenmanage::FetchRulesError)
      3.times { expect(store.flags).to be_empty }

      expect(api_client).to have_received(:get_rules).once
      expect(store.last_error.message).to eq("down")
    end

    it "bypasses the cache" do
      allow(api_client).to receive(:get_rules).and_return(rules("fresh"))
      cache.set(described_class::CACHE_KEY, JSON.generate(rules("cached")), ttl)

      store.refresh!

      expect(store.flags.keys).to eq(["fresh"])
    end
  end

  context "with a failing cache backend" do
    let(:cache) do
      Class.new(Zenmanage::Cache::Base) do
        def get(_key) = raise(Zenmanage::CacheError, "cache read down")
        def set(*) = raise(Zenmanage::CacheError, "cache write down")
      end.new
    end

    it "still serves the rules it fetched" do
      allow(api_client).to receive(:get_rules).and_return(rules("first"))

      expect(store.flags.keys).to eq(["first"])
      expect(logger).to have_received(:warn).with(/Failed to cache rules: cache write down/)
    end
  end

  describe "saved rules and the clock" do
    let(:ttl) { 3600 }

    # Moves both clocks of the process, as real time does. move_wall_clock moves only one.
    def pass(seconds)
      advance(seconds)
      move_wall_clock(seconds)
    end

    def move_wall_clock(seconds)
      @wall = (@wall || Time.now) + seconds
      allow(Time).to receive(:now) { @wall }
    end

    def down
      allow(api_client).to receive(:get_rules).and_raise(Zenmanage::FetchRulesError, "down")
    end

    def answer(key)
      allow(api_client).to receive(:get_rules).and_return(rules(key))
    end

    def new_store
      described_class.new(api_client: api_client, cache: cache, cache_ttl: ttl, logger: logger)
    end

    def save(key, asked_at:)
      entry = rules(key).merge(
        described_class::ASKED_AT_FIELD => asked_at.to_f, described_class::EXPIRES_AT_FIELD => asked_at.to_f + ttl,
      )
      cache.set(described_class::CACHE_KEY, JSON.generate(entry), ttl)
    end

    def saved_key
      JSON.parse(cache.get(described_class::CACHE_KEY))["flags"].first["key"]
    end

    it "asks the API again after a failed refresh, though the cache is still good (ZEN-2780)" do
      answer("old")
      store.flags
      down
      expect { store.refresh! }.to raise_error(Zenmanage::FetchRulesError)

      pass(described_class::RELOAD_RETRY_SECONDS + 1)
      expect(store.flags.keys).to eq(["old"])
      expect(store.last_error.message).to eq("down")

      answer("new")
      pass(described_class::RELOAD_RETRY_SECONDS + 1)
      expect(store.flags.keys).to eq(["new"])
      expect(store.last_error).to be_nil
    end

    it "asks the API after a failed refresh, though another process saved newer rules before it" do
      answer("old")
      store.flags
      pass(10)
      save("from-before-the-refresh", asked_at: Time.now)
      pass(10)
      down
      expect { store.refresh! }.to raise_error(Zenmanage::FetchRulesError)

      answer("new")
      pass(described_class::RELOAD_RETRY_SECONDS + 1)
      expect(store.flags.keys).to eq(["new"])
    end

    it "serves the saved rules when a refresh fails and there are none in memory" do
      answer("saved")
      new_store.flags
      down

      expect { store.refresh! }.to raise_error(Zenmanage::FetchRulesError)
      expect(store.flags.keys).to eq(["saved"])
    end

    it "serves saved rules past their TTL after a restart while the API is down (ZEN-2781)" do
      answer("saved")
      store.flags
      down
      pass(ttl * 24)
      restarted = new_store

      expect(restarted.flags.keys).to eq(["saved"])
      expect(restarted.last_error.message).to eq("down")

      answer("new")
      pass(described_class::RELOAD_RETRY_SECONDS + 1)
      expect(restarted.flags.keys).to eq(["new"])
    end

    it "asks the API first for saved rules past their TTL" do
      answer("saved")
      store.flags
      pass(ttl + 1)
      answer("new")

      expect(new_store.flags.keys).to eq(["new"])
    end

    it "drops saved rules 30 days past their TTL" do
      answer("saved")
      store.flags
      down
      pass(ttl + described_class::KEEP_EXPIRED_SECONDS + 1)

      expect(new_store.flags).to be_empty
    end

    it "leaves an entry that release 1.3.0 doesn't take for fresh once the TTL has passed" do
      answer("saved")
      asked_at = Time.now.to_f
      store.flags

      expires_at = JSON.parse(cache.get(described_class::CACHE_KEY))[described_class::EXPIRES_AT_FIELD]
      expect(expires_at).to be_within(5).of(asked_at + ttl)
    end

    it "reads an entry that release 1.3.0 saved" do
      allow(api_client).to receive(:get_rules)
      entry = rules("saved").merge(described_class::EXPIRES_AT_FIELD => Time.now.to_f + 10)
      cache.set(described_class::CACHE_KEY, JSON.generate(entry), ttl)

      expect(store.flags.keys).to eq(["saved"])
      expect(api_client).not_to have_received(:get_rules)
    end

    %i[flags refresh!].each do |load|
      it "doesn't put older rules back over ones saved during a slow #{load} (ZEN-2785)" do
        allow(api_client).to receive(:get_rules) do
          save("newer", asked_at: Time.now + 5)
          move_wall_clock(10)
          rules("older")
        end

        store.public_send(load)

        expect(saved_key).to eq("newer")
        expect(store.flags.keys).to eq(["newer"])
      end
    end

    it "replaces saved rules from a clock that was ahead" do
      save("future", asked_at: Time.now + 86_400)
      answer("new")

      expect(store.flags.keys).to eq(["new"])
      expect(saved_key).to eq("new")
    end

    [[[-2], false], [[-2, 3, -2], false], [[-2], true], [[-2, 0], true]].each do |hours, restarts|
      it "keeps the newest rules after clock changes of #{hours} hours, restart: #{restarts}" do
        answer("replaced")
        store.flags
        allow(cache).to receive(:set).and_raise(Zenmanage::CacheError, "disk full")
        last = restarts ? new_store : store

        hours.each_with_index do |change, index|
          move_wall_clock(change * 3600)
          pass(1)
          answer("newest#{index}")
          last.refresh!
        end
        down
        pass(2 * 3600) # the replaced rules don't say that they are from the future any more

        expect(last.flags.keys).to eq(["newest#{hours.length - 1}"])
      end
    end

    context "when the clock was set back and saving failed (ZEN-2792)" do
      before do
        answer("replaced")
        store.flags
        move_wall_clock(-ttl + 60)
        answer("newest")
        allow(cache).to receive(:set).and_raise(Zenmanage::CacheError, "disk full")
        store.refresh!
        pass(ttl + 1)
      end

      it "asks the API when the rules are due, and doesn't use the saved ones" do
        answer("later")

        expect(saved_key).to eq("replaced")
        expect(store.flags.keys).to eq(["later"])
      end

      it "keeps the rules it has when that load fails" do
        down

        expect(store.flags.keys).to eq(["newest"])
      end
    end
  end

  it "makes one request when many threads ask at once" do
    calls = Queue.new
    allow(api_client).to receive(:get_rules) do
      calls << true
      sleep(0.05)
      rules("first")
    end

    results = Array.new(8) { Thread.new { store.flags.keys } }.map(&:value)

    expect(results).to all(eq(["first"]))
    expect(calls.size).to eq(1)
  end

  it "lets other threads read the current rules while one reloads" do
    allow(api_client).to receive(:get_rules).and_return(rules("first"))
    store.flags
    advance(ttl + 1)

    release = Queue.new
    started = Queue.new
    allow(api_client).to receive(:get_rules) do
      started << true
      release.pop
      rules("second")
    end
    reloader = Thread.new { store.flags.keys }
    started.pop

    expect(store.flags.keys).to eq(["first"])
    release << true
    expect(reloader.value).to eq(["second"])
  end

  describe "hashed identifiers" do
    let(:marker) { { "algorithm" => "sha256", "salt" => "0123456789abcdef0123456789abcdef" } }

    def hashed_rules(*keys, marker: self.marker)
      rules(*keys).merge("identifier_hash" => marker)
    end

    it "stores rules under a key of their own, so an older release never reads digests as identifiers" do
      expect(described_class::CACHE_KEY).to eq("zenmanage_rules_v2")
    end

    it "keeps the marker with the flags" do
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("first"))

      loaded = store.rules

      expect(loaded.flags.keys).to eq(["first"])
      expect(loaded.identifier_hash).to be_usable
      expect(loaded.identifier_hash.salt).to eq(marker["salt"])
    end

    it "has no marker for rules that don't list digests" do
      allow(api_client).to receive(:get_rules).and_return(rules("first"))

      expect(store.rules.identifier_hash).to be_nil
    end

    it "writes the marker to the cache with the flags" do
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("first"))

      store.flags

      expect(JSON.parse(cache.get(described_class::CACHE_KEY))["identifier_hash"]).to eq(marker)
    end

    it "reads the marker back from a cached file, with the flags it belongs to" do
      allow(api_client).to receive(:get_rules)
      cache.set(described_class::CACHE_KEY, JSON.generate(hashed_rules("from-cache")), ttl)

      loaded = store.rules

      expect(loaded.flags.keys).to eq(["from-cache"])
      expect(loaded.identifier_hash.salt).to eq(marker["salt"])
      expect(api_client).not_to have_received(:get_rules)
    end

    it "reads what the store itself cached, through a second store on the same cache" do
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("first"))
      store.flags
      second = described_class.new(api_client: api_client, cache: cache, cache_ttl: ttl, logger: logger)

      expect(second.rules.identifier_hash.salt).to eq(marker["salt"])
      expect(api_client).to have_received(:get_rules).once
    end

    it "doesn't read a file cached under the key of an earlier release" do
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("from-api"))
      cache.set("zenmanage_rules", JSON.generate(rules("from-old-key")), ttl)

      expect(store.flags.keys).to eq(["from-api"])
    end

    it "replaces the marker when a reload has none, and the salt when it has another" do
      other = marker.merge("salt" => "ffffffffffffffffffffffffffffffff")
      allow(api_client).to receive(:get_rules)
        .and_return(hashed_rules("a"), hashed_rules("b", marker: other), rules("c"))

      expect(store.rules.identifier_hash.salt).to eq(marker["salt"])
      advance(ttl + 1)
      expect(store.rules.identifier_hash.salt).to eq(other["salt"])
      advance(ttl + 1)
      expect(store.rules.identifier_hash).to be_nil
    end

    it "gives a reader the flags and the marker of one file" do
      other = marker.merge("salt" => "ffffffffffffffffffffffffffffffff")
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("first"))
      before = store.rules
      advance(ttl + 1)
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("second", marker: other))
      after = store.rules

      expect([before.flags.keys, before.identifier_hash.salt]).to eq([["first"], marker["salt"]])
      expect([after.flags.keys, after.identifier_hash.salt]).to eq([["second"], other["salt"]])
    end

    it "keeps the marker of the rules in memory when a reload fails" do
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("first"))
      store.flags
      advance(ttl + 1)
      allow(api_client).to receive(:get_rules).and_raise(Zenmanage::FetchRulesError, "down")

      expect(store.rules.identifier_hash.salt).to eq(marker["salt"])
      expect(store.rules.flags.keys).to eq(["first"])
    end

    it "keeps no marker when it has no rules at all" do
      allow(api_client).to receive(:get_rules).and_raise(Zenmanage::FetchRulesError, "down")

      expect(store.rules.flags).to be_empty
      expect(store.rules.identifier_hash).to be_nil
    end

    [
      ["an unknown algorithm", { "algorithm" => "sha512", "salt" => "abc" }],
      ["no salt", { "algorithm" => "sha256" }],
      ["a salt that isn't text", { "algorithm" => "sha256", "salt" => 12_345 }],
      ["an empty salt", { "algorithm" => "sha256", "salt" => "" }],
      ["a marker that isn't an object", "sha256"],
    ].each do |description, unusable|
      it "keeps the flags, and warns once, for #{description}" do
        allow(api_client).to receive(:get_rules).and_return(hashed_rules("first", marker: unusable))

        expect(store.rules.flags.keys).to eq(["first"])
        expect(store.rules.identifier_hash).not_to be_usable
        advance(ttl + 1)
        store.rules
        expect(logger).to have_received(:warn).with(/can't use the marker/).once
      end
    end

    it "doesn't warn for a marker it can use, or for none" do
      allow(api_client).to receive(:get_rules).and_return(hashed_rules("first"), rules("second"))

      store.flags
      advance(ttl + 1)
      store.flags

      expect(logger).not_to have_received(:warn)
    end

    it "reads a marker with Symbol keys" do
      allow(api_client).to receive(:get_rules)
        .and_return("version" => "1", "flags" => [], identifier_hash: { algorithm: "sha256", salt: "abc" })

      expect(store.rules.identifier_hash).to be_usable
    end
  end
end
