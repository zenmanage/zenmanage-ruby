# frozen_string_literal: true

require "digest"

require_relative "zenmanage/version"
require_relative "zenmanage/errors"
require_relative "zenmanage/hash_access"
require_relative "zenmanage/configuration"
require_relative "zenmanage/config_builder"
require_relative "zenmanage/attribute"
require_relative "zenmanage/context"
require_relative "zenmanage/rule"
require_relative "zenmanage/target"
require_relative "zenmanage/rollout"
require_relative "zenmanage/rollout_bucket"
require_relative "zenmanage/identifier_hash"
require_relative "zenmanage/usage_report"
require_relative "zenmanage/flag"
require_relative "zenmanage/defaults_collection"
require_relative "zenmanage/rule_engine"
require_relative "zenmanage/cache/base"
require_relative "zenmanage/cache/memory_cache"
require_relative "zenmanage/cache/filesystem_cache"
require_relative "zenmanage/cache/null_cache"
require_relative "zenmanage/cache/redis_cache"
require_relative "zenmanage/api_client"
require_relative "zenmanage/rule_store"
require_relative "zenmanage/flag_manager"
require_relative "zenmanage/webhook"

# The Zenmanage SDK provides local evaluation of feature flags via
# server-side rules fetched from the Zenmanage API.
#
# @example Quick start
#   require "zenmanage"
#
#   config = Zenmanage::ConfigBuilder.create
#     .with_environment_token(ENV["ZENMANAGE_ENVIRONMENT_TOKEN"])
#     .build
#
#   client = Zenmanage::Client.new(config)
#
#   # Boolean flag
#   if client.flags.single("dark-mode").enabled?
#     puts "Dark mode is on"
#   end
#
#   # String variant
#   layout = client.flags.single("checkout-layout").as_string
#
#   # With user context
#   flags = client.flags.with_context(
#     Zenmanage::Context.single("user", "user-123", name: "Alice")
#   )
#   flags.single("beta-feature").enabled?
module Zenmanage
  # Main entry point for the Zenmanage SDK.
  #
  # @example
  #   config = Zenmanage::ConfigBuilder.create
  #     .with_environment_token("srv_my_token")
  #     .build
  #
  #   client = Zenmanage::Client.new(config)
  #   client.flags.single("my-flag").enabled?
  class Client
    # @param config [Configuration]
    def initialize(config)
      cache       = build_cache(config)
      api_client  = ApiClient.new(
        environment_token: config.environment_token,
        api_endpoint: config.api_endpoint,
        logger: config.logger,
        enable_usage_reporting: config.usage_reporting_enabled?,
        sdk_version: config.sdk_version,
        client_agent: config.client_agent,
      )
      rule_engine = RuleEngine.new

      @flag_manager = FlagManager.new(
        api_client: api_client,
        cache: cache,
        rule_engine: rule_engine,
        cache_ttl: config.cache_ttl,
        logger: config.logger,
        cache_key: cache_key(config),
      )
    end

    # Return the {FlagManager} for flag evaluation.
    #
    # Use `with_context` to scope evaluation to a specific user or entity.
    #
    # @return [FlagManager]
    def flags
      @flag_manager
    end

    private

    # Each environment gets its own entry, so clients sharing a cache can't read each
    # other's rules. A digest, because the token is a secret.
    def cache_key(config)
      digest = Digest::SHA256.hexdigest("#{config.api_endpoint}|#{config.environment_token}")

      "#{FlagManager::CACHE_KEY}_#{digest[0, 16]}"
    end

    def build_cache(config)
      return config.cache if config.cache

      case config.cache_backend
      when "filesystem"
        dir = config.cache_directory || raise(ConfigurationError, "Cache directory required for filesystem cache")
        Cache::FilesystemCache.new(dir)
      when "memory"
        Cache::MemoryCache.new
      when "null"
        Cache::NullCache.new
      else
        raise ConfigurationError, "Invalid cache backend: #{config.cache_backend}"
      end
    end
  end

  # What {Zenmanage.configure} yields.
  ConfigurationProxy = Struct.new(
    :environment_token, :cache_ttl, :cache_backend, :cache_directory, :enable_usage_reporting,
    :api_endpoint, :sdk_version, :client_agent, :logger, :cache,
    keyword_init: true
  )

  class << self
    # The globally configured client (used by Rails helpers).
    #
    # @return [Client, nil]
    attr_accessor :client

    # @return [Boolean]
    def client_configured?
      !@client.nil?
    end

    # The globally configured client's {FlagManager}.
    #
    # @example
    #   Zenmanage.flags.single("new-checkout", false).enabled?
    #
    # @return [FlagManager]
    # @raise [ConfigurationError] if no client is configured
    def flags
      current = client
      return current.flags if current

      raise ConfigurationError,
            "Zenmanage isn't configured. Call Zenmanage.configure or set ZENMANAGE_ENVIRONMENT_TOKEN."
    end

    # Configure the global client using a block. Settings the block leaves alone come
    # from the `ZENMANAGE_*` environment variables, then from the defaults.
    #
    # @example
    #   Zenmanage.configure do |c|
    #     c.environment_token = ENV["ZENMANAGE_ENVIRONMENT_TOKEN"]
    #     c.cache_ttl         = 1800
    #   end
    #
    # @return [Client]
    # @raise [ConfigurationError] if validation fails
    def configure
      options = ConfigBuilder.from_environment.to_h
      options[:logger] ||= ::Rails.logger if defined?(::Rails.logger)
      proxy = ConfigurationProxy.new(**options)
      yield proxy

      settings = proxy.to_h
      settings[:environment_token] ||= ""
      @client = Client.new(Configuration.new(**settings))
    end
  end
end

# The Rack middleware and controller helpers work without Rails; the Railtie needs it.
require_relative "zenmanage/rails/middleware"
require_relative "zenmanage/rails/controller_helpers"
require_relative "zenmanage/rails/railtie" if defined?(Rails::Railtie)
