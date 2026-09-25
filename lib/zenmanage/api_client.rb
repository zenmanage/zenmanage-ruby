# frozen_string_literal: true

require "net/http"
require "uri"
require "json"
require "openssl"

module Zenmanage
  # HTTP client that communicates with the Zenmanage API.
  #
  # The client fetches flag rules in two steps:
  # 1. Calls `/v1/flag-json` to obtain a CDN URL.
  # 2. Fetches the rules JSON from that CDN URL.
  #
  # Both steps are retried up to three times with exponential back-off.
  # Usage reporting fires-and-forgets and never raises on failure.
  class ApiClient
    DEFAULT_API_ENDPOINT = "https://api.zenmanage.com"
    RULES_PATH           = "/v1/flag-json"
    MAX_RETRIES          = 3
    RETRY_DELAY_SECONDS  = 0.1
    DEFAULT_SDK_VERSION  = "1.0.0"
    RUBY_CLIENT_AGENT    = "zenmanage-ruby"
    RAILS_CLIENT_AGENT   = "zenmanage-rails"
    HTTP_TIMEOUT         = 10

    # Errors that indicate a transient network/connection failure and are
    # worth retrying. Deliberately narrower than `StandardError` so that an
    # unexpected error unrelated to connectivity (e.g. a bug, or a test
    # double misbehaving) surfaces as a single logged failure instead of
    # being silently retried into a duplicate request.
    RETRYABLE_USAGE_ERRORS = [
      Net::OpenTimeout,
      Net::ReadTimeout,
      Errno::ECONNRESET,
      Errno::ECONNREFUSED,
      Errno::ETIMEDOUT,
      Errno::EHOSTUNREACH,
      SocketError,
      EOFError,
      IOError,
      OpenSSL::SSL::SSLError,
    ].freeze

    # @param environment_token [String]
    # @param api_endpoint [String]
    # @param logger [#debug, #info, #warn, #error]
    # @param enable_usage_reporting [Boolean]
    # @param sdk_version [String, nil]
    # @param client_agent [String, nil]
    def initialize(
      environment_token:,
      api_endpoint: DEFAULT_API_ENDPOINT,
      logger: NullLogger.new,
      enable_usage_reporting: true,
      sdk_version: nil,
      client_agent: nil
    )
      @environment_token      = environment_token
      @api_endpoint           = api_endpoint.chomp("/")
      @logger                 = logger
      @enable_usage_reporting = enable_usage_reporting
      @sdk_version            = resolve_sdk_version(sdk_version)
      @client_agent           = resolve_client_agent(client_agent)
    end

    # Fetch all flag rules from the API.
    #
    # @return [Hash] parsed rules response (`{ "version" => ..., "flags" => [...] }`)
    # @raise [FetchRulesError] after all retries are exhausted
    # @raise [InvalidRulesError] on malformed responses
    def get_rules
      last_error = nil

      MAX_RETRIES.times do |attempt|
        if attempt.positive?
          delay = RETRY_DELAY_SECONDS * (2**(attempt - 1))
          @logger.warn("Failed to fetch rules, retrying (attempt #{attempt + 1}/#{MAX_RETRIES}, delay #{delay}s)")
          sleep(delay)
        end

        cdn_url = fetch_cdn_url
        @logger.debug("Fetching rules from CDN: #{cdn_url}")

        body = http_get(cdn_url, headers: { "Accept" => "application/json" })
        data = JSON.parse(body)

        unless data.is_a?(Hash) && data.key?("version") && data["flags"].is_a?(Array)
          raise InvalidRulesError, "Invalid rules response format"
        end

        @logger.info("Successfully fetched rules (#{data["flags"].length} flags)")
        return data
      rescue InvalidRulesError
        raise
      rescue StandardError => e
        last_error = e
        @logger.warn("Error fetching rules (attempt #{attempt + 1}): #{e.message}")
      end

      raise FetchRulesError, "Failed to fetch rules after #{MAX_RETRIES} attempts: #{last_error&.message}"
    end

    # Report flag usage to the API (fire-and-forget, never raises).
    #
    # @param flag_key [String]
    # @param context [Context, nil]
    # @param default_value [Boolean, String, Numeric, Hash, Array, nil] fallback value the caller used, if any
    # @return [Thread, nil] the background thread doing the reporting, or nil
    #   when usage reporting is disabled. Callers can `join` it to wait
    #   deterministically for the report to finish (e.g. in tests).
    def report_usage(flag_key, context = nil, default_value = nil)
      unless @enable_usage_reporting
        @logger.debug("Usage reporting disabled, skipping for flag: #{flag_key}")
        return
      end

      Thread.new do
        attempt = 0
        begin
          attempt += 1
          post_usage(flag_key, usage_headers(flag_key, context, default_value))
          @logger.debug("Reported usage for flag: #{flag_key}")
        rescue *RETRYABLE_USAGE_ERRORS => e
          if attempt < MAX_RETRIES
            sleep(RETRY_DELAY_SECONDS * (2**(attempt - 1)))
            retry
          end
          @logger.warn("Failed to report usage for flag '#{flag_key}' after #{MAX_RETRIES} attempts: #{e.message}")
        rescue StandardError => e
          @logger.warn("Failed to report usage for flag '#{flag_key}': #{e.message}")
        end
      end
    end

    private

    # Headers for a usage report, including the context and the default value
    # the caller fell back to when either applies.
    #
    # @return [Hash{String => String}]
    def usage_headers(flag_key, context, default_value)
      headers = base_headers
      headers["X-ZEN-CONTEXT"] = JSON.generate(context.to_h) if context && should_send_context?(context)
      return headers if default_value.nil?

      begin
        headers["X-ZEN-DEFAULT-VALUE"] = JSON.generate({ flag_key => default_value })
      rescue StandardError => e
        @logger.debug("Failed to encode usage default value: #{e.message}")
      end

      headers
    end

    def post_usage(flag_key, headers)
      uri  = URI.parse("#{@api_endpoint}/v1/flags/#{URI.encode_www_form_component(flag_key)}/usage")
      req  = Net::HTTP::Post.new(uri)
      headers.each { |k, v| req[k] = v }
      build_http(uri).request(req)
    end

    # Fetch the CDN URL from the API metadata endpoint.
    def fetch_cdn_url
      url  = "#{@api_endpoint}#{RULES_PATH}"
      body = http_get(url, headers: base_headers)
      meta = JSON.parse(body)

      unless meta.is_a?(Hash) && meta.dig("data", "cdn") && meta.dig("data", "path")
        raise InvalidRulesError, "API response missing cdn or path fields"
      end

      cdn  = meta["data"]["cdn"]
      path = meta["data"]["path"]

      raise InvalidRulesError, "cdn or path fields are not strings" unless cdn.is_a?(String) && path.is_a?(String)

      cdn + path
    end

    def http_get(url, headers: {})
      uri  = URI.parse(url)
      http = build_http(uri)
      req  = Net::HTTP::Get.new(uri)
      headers.each { |k, v| req[k] = v }
      response = http.request(req)

      raise FetchRulesError, "HTTP #{response.code} from #{url}" unless response.is_a?(Net::HTTPSuccess)

      response.body
    end

    def build_http(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = HTTP_TIMEOUT
      http.read_timeout = HTTP_TIMEOUT
      http
    end

    def base_headers
      {
        "Accept" => "application/json",
        "Content-Type" => "application/json",
        "X-ZEN-API-KEY" => @environment_token,
        "X-ZEN-CLIENT-AGENT" => "#{@client_agent}/#{@sdk_version}",
      }
    end

    def should_send_context?(context)
      !(
        context.type == "anonymous" &&
        context.name.nil? &&
        context.identifier.nil? &&
        context.attributes.empty?
      )
    end

    def resolve_client_agent(agent)
      return agent if agent && !agent.empty?

      defined?(Rails) ? RAILS_CLIENT_AGENT : RUBY_CLIENT_AGENT
    end

    def resolve_sdk_version(version)
      return version if version && !version.empty?

      gem_version = loaded_gem_version
      gem_version && !gem_version.empty? ? gem_version : DEFAULT_SDK_VERSION
    end

    # @return [String, nil] the installed gem's version, or nil if unavailable
    def loaded_gem_version
      Gem.loaded_specs["zenmanage"]&.version&.to_s
    rescue StandardError
      nil
    end
  end
end
