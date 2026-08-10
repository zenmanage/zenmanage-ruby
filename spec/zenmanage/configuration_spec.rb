# frozen_string_literal: true

RSpec.describe Zenmanage::Configuration do
  describe '.new' do
    context 'with valid server token' do
      it 'creates a configuration' do
        config = described_class.new(environment_token: 'srv_valid_token')
        expect(config.environment_token).to eq('srv_valid_token')
      end
    end

    context 'with client token' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: 'cli_bad_token')
        end.to raise_error(Zenmanage::ConfigurationError, /client-side/)
      end
    end

    context 'with mobile token' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: 'mob_bad_token')
        end.to raise_error(Zenmanage::ConfigurationError, /client-side/)
      end
    end

    context 'with empty token' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: '')
        end.to raise_error(Zenmanage::ConfigurationError, /environment_token/)
      end
    end

    context 'with nil token' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: nil)
        end.to raise_error(Zenmanage::ConfigurationError)
      end
    end

    context 'with invalid cache backend' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: 'srv_token', cache_backend: 'redis')
        end.to raise_error(Zenmanage::ConfigurationError, /cache_backend/)
      end
    end

    context 'with negative cache TTL' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: 'srv_token', cache_ttl: -1)
        end.to raise_error(Zenmanage::ConfigurationError, /cache_ttl/)
      end
    end

    context 'with zero cache TTL' do
      it 'is valid' do
        config = described_class.new(environment_token: 'srv_token', cache_ttl: 0)
        expect(config.cache_ttl).to eq(0)
      end
    end

    context 'with filesystem backend but no directory' do
      it 'raises ConfigurationError' do
        expect do
          described_class.new(environment_token: 'srv_token', cache_backend: 'filesystem')
        end.to raise_error(Zenmanage::ConfigurationError, /cache_directory/)
      end
    end

    context 'with filesystem backend and directory' do
      it 'creates a configuration' do
        config = described_class.new(
          environment_token: 'srv_token',
          cache_backend: 'filesystem',
          cache_directory: '/tmp/test',
        )
        expect(config.cache_directory).to eq('/tmp/test')
      end
    end
  end

  describe 'defaults' do
    subject(:config) { described_class.new(environment_token: 'srv_token') }

    it 'uses the default TTL' do
      expect(config.cache_ttl).to eq(Zenmanage::Configuration::DEFAULT_CACHE_TTL)
    end

    it 'uses the memory cache backend' do
      expect(config.cache_backend).to eq('memory')
    end

    it 'uses the default API endpoint' do
      expect(config.api_endpoint).to eq(Zenmanage::Configuration::DEFAULT_API_ENDPOINT)
    end

    it 'enables usage reporting by default' do
      expect(config.usage_reporting_enabled?).to be(true)
    end
  end
end
