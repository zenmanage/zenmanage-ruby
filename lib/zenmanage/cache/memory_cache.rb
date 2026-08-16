# frozen_string_literal: true

module Zenmanage
  module Cache
    # In-process memory cache. Data is scoped to the current Ruby process and
    # does not persist across requests or restarts.
    #
    # This is the default cache backend.
    #
    # @example
    #   cache = Zenmanage::Cache::MemoryCache.new
    #   cache.set("key", "value", 60)
    #   cache.get("key") # => "value"
    class MemoryCache < Base
      # @api private
      Entry = Struct.new(:value, :expires_at)

      def initialize
        super
        @store = {}
        @mutex = Mutex.new
      end

      # @param key [String]
      # @return [String, nil]
      def get(key)
        @mutex.synchronize do
          entry = @store[key]
          return nil unless entry
          return nil if entry.expires_at && entry.expires_at < Process.clock_gettime(Process::CLOCK_MONOTONIC)

          entry.value
        end
      end

      # @param key [String]
      # @param value [String]
      # @param ttl [Integer, nil] seconds until expiry
      def set(key, value, ttl = nil)
        @mutex.synchronize do
          expires_at = ttl ? Process.clock_gettime(Process::CLOCK_MONOTONIC) + ttl : nil
          @store[key] = Entry.new(value, expires_at)
        end
      end

      # @param key [String]
      # @return [Boolean]
      def exist?(key)
        !get(key).nil?
      end

      # @param key [String]
      def delete(key)
        @mutex.synchronize { @store.delete(key) }
      end

      # Remove all cached entries.
      def clear
        @mutex.synchronize { @store.clear }
      end
    end
  end
end
