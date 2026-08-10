# frozen_string_literal: true

module Zenmanage
  # Immutable configuration object for the Zenmanage SDK.
  #
  # Use {ConfigBuilder} to construct instances via a fluent interface.
  #
  # @example
  #   config = Zenmanage::ConfigBuilder.create
  #     .with_environment_token("srv_my_token")
  #     .with_cache_ttl(3600)
  #     .build
  class Configuration
    DEFAULT_CACHE_TTL     = 3600
    DEFAULT_CACHE_BACKEND = "memory"
    DEFAULT_API_ENDPOINT  = "https://api.zenmanage.com"

    SERVER_KEY_PREFIX = "srv_"
    CLIENT_KEY_PREFIX = "cli_"
    MOBILE_KEY_PREFIX = "mob_"

    attr_reader :environment_token, :cache_ttl, :cache_backend, :cache_directory,
                :enable_usage_reporting, :api_endpoint, :sdk_version, :client_agent, :logger

    # @param environment_token [String] server environment token (must start with `srv_`)
    # @param cache_ttl [Integer] seconds rules are cached (default: 3600)
    # @param cache_backend [String] one of `"memory"`, `"filesystem"`, `"null"`
    # @param cache_directory [String, nil] required when cache_backend is `"filesystem"`
    # @param enable_usage_reporting [Boolean] send usage events to the API (default: true)
    # @param api_endpoint [String] override the Zenmanage API endpoint
    # @param sdk_version [String, nil] override the SDK version reported in the User-Agent
    # @param client_agent [String, nil] override the client agent string
    # @param logger [Logger, nil] custom logger; defaults to a null logger
    # @raise [ConfigurationError] if any validation fails
    def initialize(
      environment_token:,
      cache_ttl: DEFAULT_CACHE_TTL,
      cache_backend: DEFAULT_CACHE_BACKEND,
      cache_directory: nil,
      enable_usage_reporting: true,
      api_endpoint: DEFAULT_API_ENDPOINT,
      sdk_version: nil,
      client_agent: nil,
      logger: nil
    )
      @environment_token     = environment_token
      @cache_ttl             = cache_ttl
      @cache_backend         = cache_backend
      @cache_directory       = cache_directory
      @enable_usage_reporting = enable_usage_reporting
      @api_endpoint          = api_endpoint
      @sdk_version           = sdk_version
      @client_agent          = client_agent
      @logger                = logger || NullLogger.new

      validate!
    end

    # @return [Boolean]
    def usage_reporting_enabled?
      @enable_usage_reporting
    end

    private

    def validate!
      if environment_token.nil? || environment_token.empty?
        raise ConfigurationError, "environment_token is required"
      end

      if environment_token.start_with?(CLIENT_KEY_PREFIX)
        raise ConfigurationError,
              "client-side tokens (cli_) are not supported for server-side SDKs. Use a server token (srv_)."
      end

      if environment_token.start_with?(MOBILE_KEY_PREFIX)
        raise ConfigurationError,
              "client-side tokens (mob_) are not supported for server-side SDKs. Use a server token (srv_)."
      end

      unless environment_token.start_with?(SERVER_KEY_PREFIX)
        raise ConfigurationError,
              "Invalid environment token for Ruby SDK. Expected a case-sensitive server key prefixed with srv_."
      end

      unless cache_ttl >= 0
        raise ConfigurationError, "cache_ttl must be non-negative"
      end

      unless %w[memory filesystem null].include?(cache_backend)
        raise ConfigurationError, "cache_backend is invalid: #{cache_backend}"
      end

      if cache_backend == "filesystem" && (cache_directory.nil? || cache_directory.empty?)
        raise ConfigurationError, "cache_directory is required for filesystem cache backend"
      end
    end
  end

  # Minimal logger that discards all output.
  # @api private
  class NullLogger
    def debug(*); end
    def info(*); end
    def warn(*); end
    def error(*); end
  end
end
