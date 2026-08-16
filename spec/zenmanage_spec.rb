# frozen_string_literal: true

require "tmpdir"

RSpec.describe Zenmanage::Client do
  let(:token) { "srv_test_token" }

  # A minimal config double used to reach Client's own defensive branches
  # (e.g. an invalid cache backend) that Configuration itself would already
  # reject before Client ever sees them.
  fake_config = Struct.new(:environment_token, :api_endpoint, :logger, :sdk_version,
                           :client_agent, :cache_ttl, :cache_backend, :cache_directory) do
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
end
