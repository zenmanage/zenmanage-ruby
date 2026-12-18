# frozen_string_literal: true

require "json"

module Zenmanage
  # Holds the loaded rules for a {FlagManager} and every manager scoped from it, and
  # reloads them once they are older than the cache TTL.
  #
  # - The first load blocks every caller until it finishes.
  # - A later reload is done by one caller; the others keep reading the current rules.
  # - A failed load keeps the rules already in memory and is retried after
  #   {RELOAD_RETRY_SECONDS} (or the TTL, if that is shorter), so an outage doesn't turn
  #   every flag evaluation into a network request.
  #
  # The flags and the `identifier_hash` marker of a rules file are one unit: they are read,
  # cached and replaced together, so a reader never gets the digests of one file with the salt
  # of another.
  #
  # @api private
  class RuleStore
    # The flags of one rules file, and the marker that says their context and segment
    # identifiers are digests (`nil` when they are not).
    RuleSet = Data.define(:flags, :identifier_hash)

    # A release that matches hashed identifiers keeps the marker with the rules, and a cache it
    # wrote can hold digests. A new key keeps an older release, if the app goes back to it, from
    # reading them as identifiers.
    CACHE_KEY = "zenmanage_rules_v2"
    # Stored with the cached rules, so whoever reads them knows how old they are.
    EXPIRES_AT_FIELD = "zenmanage_expires_at"
    RELOAD_RETRY_SECONDS = 30
    NO_FLAGS = {}.freeze
    NO_RULES = RuleSet.new(NO_FLAGS, nil)

    # @return [StandardError, nil] why the last load failed, or nil if it succeeded
    attr_reader :last_error

    def initialize(api_client:, cache:, cache_ttl:, logger:, cache_key: CACHE_KEY)
      @api_client = api_client
      @cache      = cache
      @cache_key  = cache_key
      @cache_ttl  = cache_ttl
      @logger     = logger
      @rules      = nil
      @expires_at = nil
      @last_error = nil
      @warned_identifier_hash = false
      @mutex = Mutex.new
    end

    # The current flags, loading or reloading them when due. Never raises.
    #
    # @return [Hash{String => Flag}]
    def flags
      rules.flags
    end

    # The current flags with the marker of the file they came from, loading or reloading them
    # when due. Read both from this, not from {#flags} and a second call, so they match. Never
    # raises.
    #
    # @return [RuleSet]
    def rules
      reload_if_due
      @rules || NO_RULES
    end

    # Fetch the rules from the API now, bypassing the cache.
    #
    # @raise [FetchRulesError, InvalidRulesError] if they can't be fetched; the rules
    #   already in memory are kept and the load is retried as after a failed reload
    def refresh!
      @mutex.synchronize do
        load_from_api
      rescue StandardError => e
        record_failure(e)
        raise
      end
    end

    private

    def reload_if_due
      return unless due?

      if @rules.nil?
        @mutex.synchronize { load_rules if due? }
      elsif @mutex.try_lock
        begin
          load_rules if due?
        ensure
          @mutex.unlock
        end
      end
    end

    def due?
      @expires_at.nil? || now >= @expires_at
    end

    def load_rules
      rules, lifetime = cached_rules
      return load_from_api unless rules

      store(rules, lifetime)
    rescue StandardError => e
      record_failure(e)
    end

    def record_failure(error)
      @last_error = error
      @expires_at = now + [RELOAD_RETRY_SECONDS, @cache_ttl].min
      fallback = @rules ? "keeping the rules already in memory" : "falling back to configured defaults"
      @logger.warn("Failed to load rules, #{fallback}: #{error.message}")
    end

    def load_from_api
      @logger.info("Fetching rules from API")
      data  = @api_client.get_rules
      rules = build_rules(data, "Failed to parse flag from API")

      write_cache(data)
      # The TTL starts after the cache write, so the next reload can't read this same entry.
      store(rules, @cache_ttl)
      @logger.info("Rules loaded (#{rules.flags.length} flags, TTL: #{@cache_ttl}s)")
    end

    # One assignment, so a reader never sees the flags of one file with the marker of another.
    def store(rules, lifetime)
      @rules      = rules
      @expires_at = now + lifetime
      @last_error = nil
    end

    # @return [Array(RuleSet, Numeric), nil] the cached rules and how many more seconds
    #   they're good for, or nil when the cache holds no usable rules
    def cached_rules
      cached = @cache.get(@cache_key)
      return nil unless cached

      data = JSON.parse(cached)
      return nil unless data.is_a?(Hash) && data["flags"].is_a?(Array)

      lifetime = remaining_lifetime(data)
      return nil unless lifetime.positive?

      @logger.debug("Loading rules from cache")
      [build_rules(data, "Failed to parse flag"), lifetime]
    rescue StandardError => e
      @logger.warn("Failed to read cached rules: #{e.message}")
      nil
    end

    # Rules another process cached are only used for what's left of their TTL. Wall
    # clock time, because it's compared across processes.
    def remaining_lifetime(data)
      expires_at = data[EXPIRES_AT_FIELD]
      return @cache_ttl unless expires_at.is_a?(Numeric)

      [expires_at - Time.now.to_f, @cache_ttl].min
    end

    # A cache that can't be written to costs a refetch later; it doesn't cost the rules.
    def write_cache(data)
      entry = data.merge(EXPIRES_AT_FIELD => Time.now.to_f + @cache_ttl)
      @cache.set(@cache_key, JSON.generate(entry), @cache_ttl)
    rescue StandardError => e
      @logger.warn("Failed to cache rules: #{e.message}")
    end

    # The flags and the marker of a rules file. A file with no marker clears the previous one:
    # the rules are replaced, never merged.
    #
    # @return [RuleSet]
    def build_rules(data, error_prefix)
      identifier_hash = read_identifier_hash(data)

      RuleSet.new(parse(data["flags"], error_prefix), identifier_hash)
    end

    # The marker is read from what was cached too, so it comes with the flags it belongs to.
    # A marker this release can't use is kept (the rules that depend on it match nothing) and
    # reported once.
    #
    # @return [IdentifierHash, nil]
    def read_identifier_hash(data)
      identifier_hash = IdentifierHash.from_marker(data.fetch("identifier_hash") { data[:identifier_hash] })
      warn_unusable(identifier_hash) if identifier_hash && !identifier_hash.usable?
      identifier_hash
    end

    def warn_unusable(identifier_hash)
      return if @warned_identifier_hash

      @warned_identifier_hash = true
      @logger.warn(
        "The rules list identifiers as digests, but this release can't use the marker " \
        "(algorithm #{identifier_hash.algorithm.inspect}, " \
        "#{identifier_hash.salt.empty? ? "no usable salt" : "salt present"}): context and segment rules will not match",
      )
    end

    # Build flags from their payloads, dropping (and logging) any that fail.
    #
    # @return [Hash{String => Flag}]
    def parse(flag_data, error_prefix)
      flag_data.each_with_object({}) do |data, flags|
        flag = Flag.from_hash(data)
        flags[flag.key] ||= flag
      rescue StandardError => e
        @logger.warn("#{error_prefix}: #{e.message}")
      end.freeze
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
