# frozen_string_literal: true

require "ostruct"

require_relative "zenmanage/version"
require_relative "zenmanage/errors"
require_relative "zenmanage/configuration"
require_relative "zenmanage/config_builder"
require_relative "zenmanage/attribute"
require_relative "zenmanage/context"
require_relative "zenmanage/rule"
require_relative "zenmanage/target"
require_relative "zenmanage/rollout"
require_relative "zenmanage/rollout_bucket"
require_relative "zenmanage/flag"
require_relative "zenmanage/defaults_collection"
require_relative "zenmanage/rule_engine"
require_relative "zenmanage/cache/base"
require_relative "zenmanage/cache/memory_cache"
require_relative "zenmanage/cache/filesystem_cache"
require_relative "zenmanage/cache/null_cache"
require_relative "zenmanage/api_client"
require_relative "zenmanage/flag_manager"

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
        environment_token:      config.environment_token,
        api_endpoint:           config.api_endpoint,
        logger:                 config.logger,
        enable_usage_reporting: config.usage_reporting_enabled?,
        sdk_version:            config.sdk_version,
        client_agent:           config.client_agent
      )
      rule_engine = RuleEngine.new

      @flag_manager = FlagManager.new(
        api_client:  api_client,
        cache:       cache,
        rule_engine: rule_engine,
        cache_ttl:   config.cache_ttl,
        logger:      config.logger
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

    def build_cache(config)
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

  class << self
    # The globally configured client (used by Rails helpers).
    #
    # @return [Client, nil]
    attr_reader :client

    # Set the global client.
    #
    # @param client [Client]
    def client=(new_client)
      @client = new_client
    end

    # @return [Boolean]
    def client_configured?
      !@client.nil?
    end

    # Configure the global client using a block.
    #
    # @example
    #   Zenmanage.configure do |c|
    #     c.environment_token = ENV["ZENMANAGE_ENVIRONMENT_TOKEN"]
    #     c.cache_ttl         = 1800
    #   end
    def configure
      config_proxy = OpenStruct.new(
        environment_token:      nil,
        cache_ttl:              Configuration::DEFAULT_CACHE_TTL,
        cache_backend:          Configuration::DEFAULT_CACHE_BACKEND,
        cache_directory:        nil,
        enable_usage_reporting: true,
        api_endpoint:           Configuration::DEFAULT_API_ENDPOINT,
        sdk_version:            nil,
        client_agent:           nil,
        logger:                 nil
      )
      yield config_proxy

      config = Configuration.new(
        environment_token:      config_proxy.environment_token || "",
        cache_ttl:              config_proxy.cache_ttl,
        cache_backend:          config_proxy.cache_backend,
        cache_directory:        config_proxy.cache_directory,
        enable_usage_reporting: config_proxy.enable_usage_reporting,
        api_endpoint:           config_proxy.api_endpoint,
        sdk_version:            config_proxy.sdk_version,
        client_agent:           config_proxy.client_agent,
        logger:                 config_proxy.logger
      )

      @client = Client.new(config)
    end
  end
end

# Auto-require Rails integration when Rails is available.
require_relative "zenmanage/rails/middleware"
require_relative "zenmanage/rails/controller_helpers"
require_relative "zenmanage/rails/railtie" if defined?(Rails::Railtie)
