# frozen_string_literal: true

require "tmpdir"

RSpec.describe Zenmanage::Client do
  let(:token) { "srv_test_token" }

  # A minimal config double used to reach Client's own defensive branches
  # (e.g. an invalid cache backend) that Configuration itself would already
  # reject before Client ever sees them.
  fake_config = Struct.new(:environment_token, :api_endpoint, :logger, :sdk_version,
                           :client_agent, :cache_ttl, :cache_backend, :cache_directory, :cache) do
    def usage_reporting_enabled?
      true
    end
  end
  before { stub_const("FakeConfig", fake_config) }

  describe "#initialize" do
    it "builds a client with the memory cache backend by default" do
      config = Zenmanage::ConfigBuilder.create.with_environment_token(token).build
      client = described_class.new(config)
      expect(client.flags).to be_a(Zenmanage::FlagManager)
    end

    it "builds a client with the filesystem cache backend" do
      Dir.mktmpdir do |dir|
        config = Zenmanage::ConfigBuilder.create
                                         .with_environment_token(token)
                                         .with_cache_backend("filesystem")
                                         .with_cache_directory(dir)
                                         .build
        client = described_class.new(config)
        expect(client.flags).to be_a(Zenmanage::FlagManager)
      end
    end

    it "builds a client with the null cache backend" do
      config = Zenmanage::ConfigBuilder.create
                                       .with_environment_token(token)
                                       .with_cache_backend("null")
                                       .build
      client = described_class.new(config)
      expect(client.flags).to be_a(Zenmanage::FlagManager)
    end

    it "raises ConfigurationError for an invalid cache backend" do
      config = FakeConfig.new(token, "https://api.zenmanage.com", nil, nil, nil, 3600, "bogus", nil)
      expect { described_class.new(config) }.to raise_error(Zenmanage::ConfigurationError, /Invalid cache backend/)
    end
  end

  describe "#flags" do
    it "returns the same FlagManager instance across calls" do
      config = Zenmanage::ConfigBuilder.create.with_environment_token(token).build
      client = described_class.new(config)
      expect(client.flags).to equal(client.flags)
    end
  end
end

RSpec.describe Zenmanage do
  around do |example|
    original_client = described_class.client
    example.run
  ensure
    described_class.client = original_client
  end

  describe ".client=" do
    it "sets the global client" do
      client = instance_double(Zenmanage::Client)
      described_class.client = client
      expect(described_class.client).to eq(client)
    end
  end

  describe ".client_configured?" do
    it "returns false when no client is set" do
      described_class.client = nil
      expect(described_class.client_configured?).to be(false)
    end

    it "returns true once a client is set" do
      described_class.client = instance_double(Zenmanage::Client)
      expect(described_class.client_configured?).to be(true)
    end
  end

  describe ".configure" do
    it "builds and sets the global client from the yielded config proxy" do
      described_class.configure do |c|
        c.environment_token = "srv_configure_token"
        c.cache_ttl = 1800
      end

      expect(described_class.client_configured?).to be(true)
      expect(described_class.client).to be_a(Zenmanage::Client)
    end

    it "uses the module defaults when the block leaves fields untouched" do
      described_class.configure { |c| c.environment_token = "srv_configure_token" }
      expect(described_class.client.flags).to be_a(Zenmanage::FlagManager)
    end
  end

  describe ".flags" do
    it "returns the global client's FlagManager" do
      flags = instance_double(Zenmanage::FlagManager)
      described_class.client = instance_double(Zenmanage::Client, flags: flags)

      expect(described_class.flags).to eq(flags)
    end

    it "explains how to configure the SDK when there's no client" do
      described_class.client = nil

      expect { described_class.flags }.to raise_error(Zenmanage::ConfigurationError, /Zenmanage.configure/)
    end
  end

  describe ".configure with environment variables" do
    before do
      stub_const("ENV", ENV.to_h.merge("ZENMANAGE_ENVIRONMENT_TOKEN" => "srv_from_env",
                                       "ZENMANAGE_CACHE_TTL" => "120"))
    end

    it "keeps the environment's settings the block doesn't change" do
      seen = nil
      described_class.configure do |c|
        c.enable_usage_reporting = false
        seen = [c.environment_token, c.cache_ttl]
      end

      expect(seen).to eq(["srv_from_env", 120])
    end

    it "refuses a setting that doesn't exist" do
      expect { described_class.configure { |c| c.cache_tll = 1 } }.to raise_error(NoMethodError)
    end

    it "requires a token when the block clears it" do
      expect { described_class.configure { |c| c.environment_token = nil } }
        .to raise_error(Zenmanage::ConfigurationError, /required/)
    end
  end

  describe "clients sharing a cache" do
    around do |example|
      Dir.mktmpdir do |dir|
        @dir = dir
        example.run
      end
    end

    def client_for(token, api_endpoint: "https://api.zenmanage.com")
      config = Zenmanage::ConfigBuilder.create
                                       .with_environment_token(token)
                                       .with_api_endpoint(api_endpoint)
                                       .with_cache_backend("filesystem")
                                       .with_cache_directory(@dir)
                                       .with_usage_reporting(false)
                                       .build
      Zenmanage::Client.new(config)
    end

    def fetches
      a_request(:get, "https://api.zenmanage.com/v1/flag-json")
    end

    before { stub_rules_api(flags: [build_boolean_flag(key: "x")]) }

    it "share rules only within one environment" do
      client_for("srv_production").flags.all
      client_for("srv_production").flags.all
      expect(fetches).to have_been_made.once

      client_for("srv_staging").flags.all
      expect(fetches).to have_been_made.twice
    end

    it "keeps the environment token out of the cache" do
      client_for("srv_production").flags.all

      files = Dir.glob(File.join(@dir, "*"))
      expect(files.size).to eq(1)
      expect(File.read(files.first) + files.first).not_to include("srv_production")
    end

    it "keeps API endpoints apart" do
      stub_rules_api(flags: [], api_url: "https://api.staging.example.com")
      client_for("srv_same").flags.all

      expect(client_for("srv_same", api_endpoint: "https://api.staging.example.com").flags.all).to eq([])
    end
  end

  describe "a custom cache backend" do
    let(:cache) do
      Class.new(Zenmanage::Cache::Base) do
        attr_reader :writes

        def get(_key) = nil
        def set(key, value, ttl = nil) = (@writes ||= []) << [key, value, ttl]
      end.new
    end

    it "is used for the rules" do
      stub_rules_api(flags: [build_boolean_flag(key: "x")])
      config = Zenmanage::ConfigBuilder.create.with_environment_token("srv_token").with_cache(cache).build

      Zenmanage::Client.new(config).flags.all

      expect(cache.writes.map(&:first)).to contain_exactly(match(/\Azenmanage_rules_v2_\h{16}\z/))
    end

    it "must respond to get and set" do
      builder = Zenmanage::ConfigBuilder.create.with_environment_token("srv_token").with_cache(Object.new)

      expect { builder.build }.to raise_error(Zenmanage::ConfigurationError, /get and set/)
    end
  end
end
