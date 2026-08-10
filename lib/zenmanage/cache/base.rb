# frozen_string_literal: true

module Zenmanage
  module Cache
    # Abstract base class for cache backends.
    #
    # Subclass this to create a custom cache backend and pass it via
    # {ConfigBuilder#with_cache_backend} or directly to {FlagManager}.
    class Base
      # Retrieve a cached value.
      #
      # @param key [String]
      # @return [String, nil]
      def get(key)
        raise NotImplementedError, "#{self.class}#get not implemented"
      end

      # Store a value in the cache.
      #
      # @param key [String]
      # @param value [String] JSON string to cache
      # @param ttl [Integer, nil] time-to-live in seconds; +nil+ means no expiry
      def set(key, value, ttl = nil)
        raise NotImplementedError, "#{self.class}#set not implemented"
      end

      # @param key [String]
      # @return [Boolean]
      def exist?(key)
        !get(key).nil?
      end

      # Delete a cached entry.
      #
      # @param key [String]
      def delete(key)
        raise NotImplementedError, "#{self.class}#delete not implemented"
      end

      # Flush all cached entries.
      def clear
        raise NotImplementedError, "#{self.class}#clear not implemented"
      end
    end
  end
end
