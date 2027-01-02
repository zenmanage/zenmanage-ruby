# frozen_string_literal: true

module Zenmanage
  module Cache
    # Redis-backed cache. Every process and server that uses the same Redis shares the rules.
    #
    # Needs the `redis` gem, which the SDK doesn't install: add it to your Gemfile.
    #
    # @example With a URL
    #   cache = Zenmanage::Cache::RedisCache.new(url: ENV.fetch("REDIS_URL"))
    #
    # @example With a client your app already has
    #   cache = Zenmanage::Cache::RedisCache.new(redis: Redis.new(timeout: 2, reconnect_attempts: 0))
    class RedisCache < Base
      # Seconds to wait for Redis, for a cache made from a URL.
      DEFAULT_TIMEOUT = 2

      # Pass either +url+ or +redis+.
      #
      # @param url [String, nil] such as `redis://localhost:6379/0`
      # @param redis [Redis, nil] your own client, or anything with `get(key)`, `set(key, value, ex:)`
      #   and `del(key)`. Its own time limits apply, so set them on it.
      # @param key_prefix [String] goes in front of every key
      # @param timeout [Numeric] seconds to wait for a connection, and for an answer. Only used with +url+.
      # @raise [ConfigurationError] if an argument is wrong or the `redis` gem is missing
      def initialize(url: nil, redis: nil, key_prefix: "", timeout: DEFAULT_TIMEOUT)
        super()
        raise ConfigurationError, "RedisCache needs either a url or a redis client" if url.nil? == redis.nil?

        @own_client = redis.nil?
        @redis      = redis || connect(url, timeout)
        @key_prefix = key_prefix
        @keys       = {}
        @mutex      = Mutex.new
      end

      # @param key [String]
      # @return [String, nil]
      # @raise [CacheError] if Redis can't be read
      def get(key)
        value = call("get", key) { |redis, name| redis.get(name) }
        # Read as UTF-8 whatever the process locale says; rules can hold any text.
        value && String.new(value, encoding: Encoding::UTF_8)
      end

      # @param key [String]
      # @param value [String]
      # @param ttl [Integer, nil] seconds until expiry
      # @raise [CacheError] if Redis can't be written to
      def set(key, value, ttl = nil)
        # Redis takes whole seconds and refuses zero.
        options = ttl ? { ex: [ttl.ceil, 1].max } : {}
        call("set", key) { |redis, name| redis.set(name, value, **options) }
      end

      # @param key [String]
      # @raise [CacheError] if Redis can't be written to
      def delete(key)
        call("del", key) { |redis, name| redis.del(name) }
      end

      # Remove the entries this object has read or written. Anything else in Redis stays.
      #
      # @raise [CacheError] if Redis can't be written to
      def clear
        @mutex.synchronize { @keys.keys }.each { |key| delete(key) }
      end

      private

      def connect(url, timeout)
        unless timeout.is_a?(Numeric) && timeout.positive?
          raise ConfigurationError, "The RedisCache timeout must be a positive number of seconds"
        end

        load_redis_gem
        # The gem's own retry would also retry a call that timed out, and wait twice as long.
        ::Redis.new(url: url, connect_timeout: timeout, read_timeout: timeout, write_timeout: timeout,
                    reconnect_attempts: 0)
      rescue ArgumentError, URI::Error
        # Without the original error, whose message can hold the password in the URL.
        raise ConfigurationError, "The RedisCache url isn't a valid Redis URL", cause: nil
      end

      def load_redis_gem
        require "redis"
      rescue LoadError
        raise ConfigurationError, "RedisCache needs the redis gem. Add `gem \"redis\"` to your Gemfile."
      end

      def call(command, key)
        retried = false
        @mutex.synchronize { @keys[key] = true }
        begin
          yield @redis, "#{@key_prefix}#{key}"
        rescue StandardError => e
          if !retried && command != "set" && dropped?(e)
            retried = true
            retry
          end
          raise CacheError, "Redis #{command} failed: #{e.message}"
        end
      end

      # Whether Redis closed the connection since the last call, as it does with an idle one. That
      # shows at once, so a second try costs no wait. A client from the app does its own retries.
      #
      # A `set` isn't tried again: Redis may have done the first one, and another process may have
      # saved newer rules since. The SDK reads the cache right before it saves, which reconnects.
      def dropped?(error)
        return false unless @own_client && error.is_a?(::Redis::ConnectionError)

        !(defined?(::RedisClient::TimeoutError) && error.cause.is_a?(::RedisClient::TimeoutError))
      end
    end
  end
end
