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
end
