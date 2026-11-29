# frozen_string_literal: true

require "fileutils"
require "json"
require "digest"

module Zenmanage
  module Cache
    # Filesystem-backed cache. Stores entries as JSON files on disk so they
    # survive process restarts and can be shared between workers.
    #
    # @example
    #   cache = Zenmanage::Cache::FilesystemCache.new("/tmp/zenmanage")
    class FilesystemCache < Base
      # @param directory [String] path to the cache directory
      # @raise [CacheError] if the directory cannot be created
      def initialize(directory)
        super()
        @directory = directory
        FileUtils.mkdir_p(@directory)
      rescue SystemCallError => e
        raise CacheError, "Failed to create cache directory '#{directory}': #{e.message}"
      end

      # @param key [String]
      # @return [String, nil]
      def get(key)
        path = cache_path(key)
        return nil unless File.exist?(path)

        # Read as UTF-8 whatever the process locale says; rules can hold any text.
        raw = File.read(path, encoding: "UTF-8")
        data = JSON.parse(raw)

        if data["expires_at"] && data["expires_at"] < Time.now.to_f
          begin
            File.delete(path)
          rescue StandardError
            nil
          end
          return nil
        end

        data["value"]
      rescue JSON::ParserError, SystemCallError
        nil
      end

      # @param key [String]
      # @param value [String]
      # @param ttl [Integer, nil] seconds until expiry
      def set(key, value, ttl = nil)
        path    = cache_path(key)
        expires = ttl ? Time.now.to_f + ttl : nil
        payload = JSON.generate("value" => value, "expires_at" => expires)
        File.write(path, payload, encoding: "UTF-8")
      rescue SystemCallError => e
        raise CacheError, "Failed to write cache entry '#{key}': #{e.message}"
      end

      # @param key [String]
      def delete(key)
        File.delete(cache_path(key))
      rescue Errno::ENOENT
        nil
      rescue SystemCallError => e
        raise CacheError, "Failed to delete cache entry '#{key}': #{e.message}"
      end

      # Remove all cached entries in the cache directory.
      def clear
        Dir.glob(File.join(@directory, "*.zen_cache")).each do |f|
          File.delete(f)
        rescue StandardError
          nil
        end
      end

      private

      # Map a cache key to a safe filename.
      def cache_path(key)
        safe = Digest::SHA256.hexdigest(key)[0, 32]
        File.join(@directory, "#{safe}.zen_cache")
      end
    end
  end
end
