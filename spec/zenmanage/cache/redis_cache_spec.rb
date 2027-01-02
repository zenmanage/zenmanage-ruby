# frozen_string_literal: true

require "redis"
require "securerandom"
require "socket"

RSpec.describe Zenmanage::Cache::RedisCache do
  address = ENV.fetch("ZENMANAGE_TEST_REDIS_URL", nil)
  raise "CI must run these specs against a Redis: set ZENMANAGE_TEST_REDIS_URL" if ENV["CI"] && address.nil?

  def closed_port
    server = TCPServer.new("127.0.0.1", 0)
    server.addr[1]
  ensure
    server.close
  end

  # Accepts connections and never answers.
  def with_silent_server
    server = TCPServer.new("127.0.0.1", 0)
    yield "redis://127.0.0.1:#{server.addr[1]}/0"
  ensure
    server.close
  end

  def elapsed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end

  describe "the arguments" do
    it "needs either a url or a client" do
      message = /either a url or a redis client/
      expect { described_class.new }.to raise_error(Zenmanage::ConfigurationError, message)
      expect { described_class.new(url: "redis://localhost", redis: Object.new) }
        .to raise_error(Zenmanage::ConfigurationError, message)
    end

    it "refuses a timeout that would mean no limit" do
      [nil, 0, -1].each do |timeout|
        expect { described_class.new(url: "redis://localhost", timeout: timeout) }
          .to raise_error(Zenmanage::ConfigurationError, /timeout/)
      end
    end

    it "refuses a url that isn't a Redis URL, without showing its password" do
      ["http://:hunter2@localhost", "redis://:hunter2@local host", "redis://:hunter2@localhost/x"].each do |url|
        expect { described_class.new(url: url) }.to raise_error(Zenmanage::ConfigurationError) { |error|
          expect(error.full_message).not_to include("hunter2")
          expect(error.cause).to be_nil
        }
      end
    end

    it "limits each wait to 2 seconds by default, and doesn't let the gem try again" do
      allow(Redis).to receive(:new).and_call_original
      described_class.new(url: "redis://localhost")
      described_class.new(url: "redis://localhost", timeout: 0.5)

      [2, 0.5].each do |seconds|
        expect(Redis).to have_received(:new).with(
          url: "redis://localhost",
          connect_timeout: seconds,
          read_timeout: seconds,
          write_timeout: seconds,
          reconnect_attempts: 0,
        )
      end
    end
  end

  describe "without the redis gem" do
    it "says which gem is missing" do
      cache = described_class.allocate
      allow(cache).to receive(:require).with("redis").and_raise(LoadError)

      expect { cache.send(:initialize, url: "redis://localhost") }
        .to raise_error(Zenmanage::ConfigurationError, /Add `gem "redis"` to your Gemfile/)
    end

    it "isn't a dependency of the gem" do
      spec = Dir.chdir(File.expand_path("../../..", __dir__)) { Gem::Specification.load("zenmanage.gemspec") }

      expect(spec.runtime_dependencies).to be_empty
    end
  end

  describe "with a client that isn't from the redis gem" do
    let(:client) { double("client", get: "value", set: "OK", del: 1) }

    before { hide_const("Redis") }

    it "uses it without the gem" do
      cache = described_class.new(redis: client, key_prefix: "app:")
      cache.set("key", "value", 60)

      expect(cache.get("key")).to eq("value")
      cache.clear
      expect(client).to have_received(:set).with("app:key", "value", ex: 60)
      expect(client).to have_received(:del).with("app:key")
    end

    it "raises its errors as cache errors, and leaves trying again to it" do
      allow(client).to receive(:get).and_raise(IOError, "closed")

      expect { described_class.new(redis: client).get("key") }
        .to raise_error(Zenmanage::CacheError, "Redis get failed: closed")
      expect(client).to have_received(:get).once
    end
  end

  describe "when Redis can't be reached" do
    it "raises a cache error that doesn't show the password" do
      cache = described_class.new(url: "redis://:hunter2@127.0.0.1:#{closed_port}/0")

      [-> { cache.get("key") }, -> { cache.set("key", "value", 60) }, -> { cache.delete("key") }].each do |call|
        expect(&call).to raise_error(Zenmanage::CacheError, /\ARedis \w+ failed: /) { |error|
          expect(error.full_message).not_to include("hunter2")
        }
      end
    end

    it "gives up on a Redis that never answers after one timeout" do
      with_silent_server do |url|
        cache = described_class.new(url: url, timeout: 0.3)

        seconds = elapsed { expect { cache.get("key") }.to raise_error(Zenmanage::CacheError) }
        expect(seconds).to be_between(0.25, 0.55)
      end
    end
  end

  describe "as the cache of a client" do
    def client(cache, token:, ttl: 3600)
      config = Zenmanage::ConfigBuilder.create.with_environment_token(token).with_cache(cache).with_cache_ttl(ttl)
                                       .with_usage_reporting(false).with_logger(logger).build
      Zenmanage::Client.new(config)
    end

    def enabled?(client)
      client.flags.single("beta", false).enabled?
    end

    let(:logger) { instance_double(Logger, debug: nil, info: nil, warn: nil, error: nil) }
    let(:token) { "srv_#{SecureRandom.hex(8)}" }
    let(:rules_request) { a_request(:get, "https://api.zenmanage.com/v1/flag-json") }

    before { stub_rules_api(flags: [build_boolean_flag(key: "beta")]) }

    it "still evaluates from the API when Redis is down" do
      expect(enabled?(client(described_class.new(url: "redis://127.0.0.1:#{closed_port}/0"), token: token))).to be(true)
      expect(logger).to have_received(:warn).with(/Failed to cache rules: Redis set failed/)
    end

    it "still evaluates from the API when Redis never answers" do
      with_silent_server do |url|
        cache = described_class.new(url: url, timeout: 0.3)

        # A load reads the cache, reads it again before it saves, and saves.
        seconds = elapsed { expect(enabled?(client(cache, token: token))).to be(true) }
        expect(seconds).to be_between(0.8, 1.6)
      end
    end

    context "with a real Redis", skip: ("ZENMANAGE_TEST_REDIS_URL isn't set" unless address) do
      let(:redis_url) { address }
      let(:redis) { Redis.new(url: redis_url, timeout: 2) }
      let(:caches) { [] }
      let(:prefix) { "zenmanage-spec-#{SecureRandom.hex(8)}:" }

      after do
        caches.each(&:clear)
        redis.close
      end

      def new_cache(**options)
        options = { url: redis_url } unless options.key?(:redis)
        described_class.new(key_prefix: prefix, **options).tap { |cache| caches << cache }
      end

      def drop_connection(cache)
        id = cache.instance_variable_get(:@redis).call("CLIENT", "ID")
        redis.call("CLIENT", "KILL", "ID", id)
      end

      def entry_name(token)
        "#{prefix}zenmanage_rules_v2_#{Digest::SHA256.hexdigest("https://api.zenmanage.com|#{token}")[0, 16]}"
      end

      it "shares one entry between two clients, with one rules request" do
        expect(enabled?(client(new_cache, token: token))).to be(true)
        expect(enabled?(client(new_cache(redis: redis), token: token))).to be(true)

        expect(rules_request).to have_been_made.once
      end

      it "keeps the rules of two environments apart" do
        expect(enabled?(client(new_cache, token: token))).to be(true)
        stub_rules_api(flags: [build_boolean_flag(key: "beta", enabled: false)])
        other = "#{token}_other"

        expect(enabled?(client(new_cache, token: other))).to be(false)
        expect(enabled?(client(new_cache, token: token))).to be(true)
        expect(rules_request).to have_been_made.twice
        expect(redis.exists(entry_name(token), entry_name(other))).to eq(2)
      end

      it "uses the saved rules after the TTL while the API is down" do
        enabled?(client(new_cache, token: token, ttl: 1))
        sleep(1.1)
        stub_request(:get, "https://api.zenmanage.com/v1/flag-json").to_return(status: 403)

        expect(enabled?(client(new_cache, token: token, ttl: 1))).to be(true)
        expect(rules_request).to have_been_made.twice
      end

      it "gives the entry a lifetime of the TTL plus 30 days" do
        enabled?(client(new_cache, token: token, ttl: 600))

        lifetime = 600 + (30 * 24 * 3600)
        expect(redis.ttl(entry_name(token))).to be_between(lifetime - 10, lifetime)
      end

      it "stores a value as it is given, and reads it as UTF-8" do
        cache = new_cache
        cache.set("text", "{\"name\":\"Zoë 🎉\"}", 60)

        expect(redis.get("#{prefix}text")).to eq("{\"name\":\"Zoë 🎉\"}")
        expect(cache.get("text")).to eq("{\"name\":\"Zoë 🎉\"}")
        expect(cache.get("text").encoding).to eq(Encoding::UTF_8)
      end

      it "returns nil for a missing key" do
        expect(new_cache.get("missing")).to be_nil
      end

      it "sets no expiry without a ttl, and rounds a part of a second up" do
        cache = new_cache
        cache.set("forever", "value")
        cache.set("short", "value", 0.2)

        expect(redis.ttl("#{prefix}forever")).to eq(-1)
        expect(redis.ttl("#{prefix}short")).to eq(1)
      end

      it "deletes one entry" do
        cache = new_cache
        %w[a b].each { |key| cache.set(key, "value", 60) }
        cache.delete("a")

        expect(%w[a b].map { |key| cache.exist?(key) }).to eq([false, true])
      end

      it "clears the entries it has read or written, and nothing else" do
        writer = new_cache
        writer.set("written", "value", 60)
        writer.set("read", "value", 60)
        writer.set("untouched", "value", 60)
        cache = new_cache
        cache.get("read")
        cache.set("own", "value", 60)
        cache.clear

        expect(%w[written read untouched own].map { |key| writer.exist?(key) }).to eq([true, false, true, false])
      end

      it "connects again when Redis closed an idle connection" do
        cache = new_cache
        cache.set("key", "value", 60)
        drop_connection(cache)
        expect(cache.get("key")).to eq("value")

        drop_connection(cache)
        cache.delete("key")
        expect(cache.get("key")).to be_nil
      end

      it "doesn't repeat a write that Redis may have done" do
        cache = new_cache
        cache.get("key")
        drop_connection(cache)

        expect { cache.set("key", "value", 60) }.to raise_error(Zenmanage::CacheError)
        expect(cache.get("key")).to be_nil
      end

      it "raises what Redis refuses" do
        redis.rpush("#{prefix}list", "value")
        cache = new_cache

        expect { cache.get("list") }.to raise_error(Zenmanage::CacheError, /WRONGTYPE/)
      end
    end
  end
end
