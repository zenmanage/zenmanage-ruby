# frozen_string_literal: true

RSpec.describe Zenmanage::ConfigBuilder do
  describe '.create' do
    it 'returns a ConfigBuilder instance' do
      expect(described_class.create).to be_a(described_class)
    end
  end

  describe '#build' do
    subject(:config) do
      described_class.create
                     .with_environment_token('srv_test_token')
                     .build
    end

    it 'creates a Configuration' do
      expect(config).to be_a(Zenmanage::Configuration)
    end

    it 'sets the environment token' do
      expect(config.environment_token).to eq('srv_test_token')
    end
  end

  describe 'fluent interface' do
    let(:builder) { described_class.create.with_environment_token('srv_token') }

    it 'sets cache TTL' do
      config = builder.with_cache_ttl(600).build
      expect(config.cache_ttl).to eq(600)
    end

    it 'sets cache backend' do
      config = builder.with_cache_backend('memory').build
      expect(config.cache_backend).to eq('memory')
    end

    it 'sets null cache backend' do
      config = builder.with_cache_backend('null').build
      expect(config.cache_backend).to eq('null')
    end

    it 'sets filesystem backend with directory' do
      config = builder.with_cache_backend('filesystem').with_cache_directory('/tmp').build
      expect(config.cache_backend).to eq('filesystem')
      expect(config.cache_directory).to eq('/tmp')
    end

    it 'sets API endpoint' do
      config = builder.with_api_endpoint('https://custom.example.com').build
      expect(config.api_endpoint).to eq('https://custom.example.com')
    end

    it 'disables usage reporting' do
      config = builder.with_usage_reporting(false).build
      expect(config.usage_reporting_enabled?).to be(false)
    end

    it 'sets logger' do
      logger = Logger.new(nil)
      config = builder.with_logger(logger).build
      expect(config.logger).to be(logger)
    end
  end

  describe '.from_environment' do
    around do |example|
      original_env = ENV.to_h.slice(
        'ZENMANAGE_ENVIRONMENT_TOKEN',
        'ZENMANAGE_CACHE_TTL',
        'ZENMANAGE_CACHE_BACKEND',
        'ZENMANAGE_CACHE_DIR',
        'ZENMANAGE_ENABLE_USAGE_REPORTING',
        'ZENMANAGE_API_ENDPOINT',
      )
      example.run
    ensure
      original_env.each { |k, v| ENV[k] = v }
      (ENV.keys - original_env.keys).select { |k| k.start_with?('ZENMANAGE_') }.each { |k| ENV.delete(k) }
    end

    it 'reads ZENMANAGE_ENVIRONMENT_TOKEN' do
      ENV['ZENMANAGE_ENVIRONMENT_TOKEN'] = 'srv_env_token'
      config = described_class.from_environment.build
      expect(config.environment_token).to eq('srv_env_token')
    end

    it 'reads ZENMANAGE_CACHE_TTL' do
      ENV['ZENMANAGE_ENVIRONMENT_TOKEN'] = 'srv_token'
      ENV['ZENMANAGE_CACHE_TTL'] = '900'
      config = described_class.from_environment.build
      expect(config.cache_ttl).to eq(900)
    end

    it 'reads ZENMANAGE_API_ENDPOINT' do
      ENV['ZENMANAGE_ENVIRONMENT_TOKEN'] = 'srv_token'
      ENV['ZENMANAGE_API_ENDPOINT'] = 'https://custom.example.com'
      config = described_class.from_environment.build
      expect(config.api_endpoint).to eq('https://custom.example.com')
    end

    it "disables usage reporting when env var is 'false'" do
      ENV['ZENMANAGE_ENVIRONMENT_TOKEN'] = 'srv_token'
      ENV['ZENMANAGE_ENABLE_USAGE_REPORTING'] = 'false'
      config = described_class.from_environment.build
      expect(config.usage_reporting_enabled?).to be(false)
    end
  end
end
