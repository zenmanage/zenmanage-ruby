# frozen_string_literal: true

module Zenmanage
  # Fluent builder for creating {Configuration} objects.
  #
  # @example Basic usage
  #   config = Zenmanage::ConfigBuilder.create
  #     .with_environment_token("srv_my_token")
  #     .build
  #
  # @example From environment variables
  #   config = Zenmanage::ConfigBuilder.from_environment.build
  #
  # @example Full configuration
  #   config = Zenmanage::ConfigBuilder.create
  #     .with_environment_token("srv_my_token")
  #     .with_cache_ttl(7200)
  #     .with_cache_backend("filesystem")
  #     .with_cache_directory("/tmp/zenmanage")
  #     .with_usage_reporting(true)
  #     .with_api_endpoint("https://api.zenmanage.com")
  #     .build
  class ConfigBuilder
    def initialize
      @environment_token      = nil
      @cache_ttl              = Configuration::DEFAULT_CACHE_TTL
      @cache_backend          = Configuration::DEFAULT_CACHE_BACKEND
      @cache_directory        = nil
      @enable_usage_reporting = true
      @api_endpoint           = Configuration::DEFAULT_API_ENDPOINT
      @sdk_version            = nil
      @client_agent           = nil
      @logger                 = nil
    end

    # Create a new ConfigBuilder instance.
    #
    # @return [ConfigBuilder]
    def self.create
      new
    end

    # Create a ConfigBuilder pre-populated from environment variables.
    #
    # Reads the following environment variables:
    # - `ZENMANAGE_ENVIRONMENT_TOKEN`
    # - `ZENMANAGE_CACHE_TTL`
    # - `ZENMANAGE_CACHE_BACKEND`
    # - `ZENMANAGE_CACHE_DIR`
    # - `ZENMANAGE_ENABLE_USAGE_REPORTING`
    # - `ZENMANAGE_API_ENDPOINT`
    #
    # @return [ConfigBuilder]
    def self.from_environment
      builder = new

      token = ENV["ZENMANAGE_ENVIRONMENT_TOKEN"]
      builder.with_environment_token(token) if token && !token.empty?

      cache_ttl = ENV["ZENMANAGE_CACHE_TTL"]
      builder.with_cache_ttl(cache_ttl.to_i) if cache_ttl && cache_ttl.match?(/\A\d+\z/)

      cache_backend = ENV["ZENMANAGE_CACHE_BACKEND"]
      builder.with_cache_backend(cache_backend) if cache_backend && !cache_backend.empty?

      cache_dir = ENV["ZENMANAGE_CACHE_DIR"]
      builder.with_cache_directory(cache_dir) if cache_dir && !cache_dir.empty?

      usage_reporting = ENV["ZENMANAGE_ENABLE_USAGE_REPORTING"]
      if usage_reporting
        case usage_reporting.downcase
        when "true", "1"  then builder.with_usage_reporting(true)
        when "false", "0" then builder.with_usage_reporting(false)
        end
      end

      api_endpoint = ENV["ZENMANAGE_API_ENDPOINT"]
      builder.with_api_endpoint(api_endpoint) if api_endpoint && !api_endpoint.empty?

      builder
    end

    # Set the environment token (required).
    #
    # @param token [String] server key starting with `srv_`
    # @return [self]
    def with_environment_token(token)
      @environment_token = token
      self
    end

    # Set the cache time-to-live in seconds.
    #
    # @param ttl [Integer]
    # @return [self]
    def with_cache_ttl(ttl)
      @cache_ttl = ttl
      self
    end

    # Set the cache backend (`"memory"`, `"filesystem"`, or `"null"`).
    #
    # @param backend [String]
    # @return [self]
    def with_cache_backend(backend)
      @cache_backend = backend
      self
    end

    # Set the directory for filesystem caching.
    #
    # @param directory [String]
    # @return [self]
    def with_cache_directory(directory)
      @cache_directory = directory
      self
    end

    # Enable or disable usage reporting.
    #
    # @param enabled [Boolean]
    # @return [self]
    def with_usage_reporting(enabled)
      @enable_usage_reporting = enabled
      self
    end

    # @deprecated Use {#with_usage_reporting} instead.
    def enable_usage_reporting
      with_usage_reporting(true)
    end

    # @deprecated Use {#with_usage_reporting} instead.
    def disable_usage_reporting
      with_usage_reporting(false)
    end

    # Set a custom API endpoint.
    #
    # @param endpoint [String]
    # @return [self]
    def with_api_endpoint(endpoint)
      @api_endpoint = endpoint
      self
    end

    # Override the SDK version reported in request headers.
    #
    # @param version [String]
    # @return [self]
    def with_sdk_version(version)
      @sdk_version = version
      self
    end

    # Override the client agent string reported in request headers.
    #
    # @param agent [String]
    # @return [self]
    def with_client_agent(agent)
      @client_agent = agent
      self
    end

    # Set a custom logger.
    #
    # @param logger [#debug, #info, #warn, #error]
    # @return [self]
    def with_logger(logger)
      @logger = logger
      self
    end

    # Build and return the {Configuration} object.
    #
    # @return [Configuration]
    # @raise [ConfigurationError] if validation fails
    def build
      Configuration.new(
        environment_token:      @environment_token || "",
        cache_ttl:              @cache_ttl,
        cache_backend:          @cache_backend,
        cache_directory:        @cache_directory,
        enable_usage_reporting: @enable_usage_reporting,
        api_endpoint:           @api_endpoint,
        sdk_version:            @sdk_version,
        client_agent:           @client_agent,
        logger:                 @logger
      )
    end
  end
end
