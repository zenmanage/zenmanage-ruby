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
  # - After a failed refresh the next load asks the API, since the cache still holds the rules
  #   the refresh was to replace.
  # - The cache keeps the rules long past their TTL. Those are used only when the API can't be
  #   reached, such as after a restart during an outage.
  #
  # The flags and the `identifier_hash` marker of a rules file are one unit: they are read,
  # cached and replaced together, so a reader never gets the digests of one file with the salt
  # of another.
  #
  # @api private
  class RuleStore
    # The flags of one rules file, and the marker that says their context and segment
    # identifiers are digests (`nil` when they are not). `asked_at` is when the API was asked for
    # the file, in Unix seconds, so that the newer of two can be told. It is `nil` for a cache
    # entry that doesn't say, which the SDK didn't write.
    RuleSet = Data.define(:flags, :identifier_hash, :asked_at) do
      def newer_than?(others)
        others.nil? || (!asked_at.nil? && asked_at > (others.asked_at || 0))
      end
    end

    # Rules from the cache, and for how many more seconds they are good.
    SavedRules = Data.define(:rules, :lifetime)

    # A release that matches hashed identifiers keeps the marker with the rules, and a cache it
    # wrote can hold digests. A new key keeps an older release, if the app goes back to it, from
    # reading them as identifiers.
    CACHE_KEY = "zenmanage_rules_v2"
    # Stored with the cached rules, so whoever reads them knows how old they are.
    EXPIRES_AT_FIELD = "zenmanage_expires_at"
    # And this one, so they know which of two files is the newer one.
    ASKED_AT_FIELD = "zenmanage_asked_at"
    RELOAD_RETRY_SECONDS = 30
    # How long past the TTL the cache keeps the rules, for an app that restarts while the API is
    # down. An older release that reads the same entry goes by EXPIRES_AT_FIELD, so it doesn't
    # take old rules for fresh ones.
    KEEP_EXPIRED_SECONDS = 30 * 24 * 3600
    # How far the clocks of two processes can be apart. A time further ahead means that a clock
    # was set back, and the rules could seem new for years.
    CLOCK_TOLERANCE_SECONDS = 30
    NO_FLAGS = {}.freeze
    NO_RULES = RuleSet.new(NO_FLAGS, nil, nil)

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
      # Set from the start of a refresh until a load works.
      @refresh_due = false
      # The time in the cache entry that was last read or saved, as it is there, and that of the
      # last entry that rules from the API have replaced.
      @entry_time = nil
      @replaced_entry_time = nil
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
    #   already in memory are kept and the load is retried as after a failed reload, from the API
    def refresh!
      @mutex.synchronize do
        @refresh_due = true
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
      saved = saved_rules unless @refresh_due
      return load_from_api unless saved&.lifetime&.positive? && usable?(saved.rules)

      @logger.debug("Loading rules from cache")
      store(saved.rules, saved.lifetime)
    rescue StandardError => e
      record_failure(e)
    end

    # Rules that don't say when they were asked for were put in the cache by the app, and are used
    # each time they are due.
    def usable?(saved)
      saved.asked_at.nil? || newer?(saved, @rules)
    end

    # Whether another process asked later for the rules that were just read from the cache. When
    # saving rules from the API failed, the cache still has the entry they replaced. It isn't newer,
    # even if the clock was set back since.
    def newer?(saved, others)
      was_replaced = @entry_time && @entry_time == @replaced_entry_time
      saved.newer_than?(others) && (others.nil? || !was_replaced)
    end

    def record_failure(error)
      @last_error = error
      use_old_rules
      @expires_at = now + [RELOAD_RETRY_SECONDS, @cache_ttl].min
      fallback = @rules ? "keeping the old rules" : "falling back to configured defaults"
      @logger.warn("Failed to load rules, #{fallback}: #{error.message}")
    end

    # The old rules can be the saved ones, however old they are: when an app starts during an
    # outage, or when another process saved newer ones. When a refresh failed, an app that has
    # rules keeps those.
    def use_old_rules
      return if @rules && @refresh_due

      saved = saved_rules
      @rules = saved.rules if saved && newer?(saved.rules, @rules)
    end

    def load_from_api
      @logger.info("Fetching rules from API")
      asked_at = Time.now.to_f
      entry_before = @entry_time
      data  = @api_client.get_rules
      rules = build_rules(data, "Failed to parse flag from API", asked_at)

      @replaced_entry_time = entry_before
      store(rules, @cache_ttl)
      save(data, rules)
      @logger.info("Rules loaded (#{@rules.flags.length} flags, TTL: #{@cache_ttl}s)")
    end

    # One assignment, so a reader never sees the flags of one file with the marker of another.
    def store(rules, lifetime)
      @rules       = rules
      @expires_at  = now + lifetime
      @last_error  = nil
      @refresh_due = false
    end

    # Another process can have asked later and saved its rules already. Those stay, and are used
    # here too.
    def save(data, rules)
      saved = saved_rules
      if saved && newer?(saved.rules, rules)
        store(saved.rules, [saved.lifetime, 0].max)
      else
        @replaced_entry_time = @entry_time
        write_cache(data, rules.asked_at)
      end
    end

    # @return [SavedRules, nil] the rules in the cache, however old, or nil when it holds none
    #   that can be read
    def saved_rules
      cached = @cache.get(@cache_key)
      return nil unless cached

      data = JSON.parse(cached)
      return nil unless data.is_a?(Hash) && data["flags"].is_a?(Array)

      @entry_time = data[ASKED_AT_FIELD] || data[EXPIRES_AT_FIELD]
      asked_at = read_asked_at(data)
      SavedRules.new(build_rules(data, "Failed to parse flag", asked_at), remaining_lifetime(data, asked_at))
    rescue StandardError => e
      @logger.warn("Failed to read cached rules: #{e.message}")
      nil
    end

    # When the API was asked for cached rules. Release 1.3.0 saved only when they expire. A time
    # that makes no sense counts as long ago.
    def read_asked_at(data)
      asked_at = data.fetch(ASKED_AT_FIELD) do
        expires_at = data[EXPIRES_AT_FIELD]
        expires_at.is_a?(Numeric) ? [expires_at - @cache_ttl, Time.now.to_f].min : nil
      end
      return asked_at if asked_at.nil?

      asked_at.is_a?(Numeric) && asked_at.between?(0, Time.now.to_f + CLOCK_TOLERANCE_SECONDS) ? asked_at : 0
    end

    # Rules another process cached are only used for what's left of their TTL. Wall
    # clock time, because it's compared across processes.
    def remaining_lifetime(data, asked_at)
      return 0 if asked_at&.zero?

      expires_at = data[EXPIRES_AT_FIELD]
      return @cache_ttl unless expires_at.is_a?(Numeric)

      [expires_at - Time.now.to_f, @cache_ttl].min
    end

    # A cache that can't be written to costs a refetch later; it doesn't cost the rules.
    def write_cache(data, asked_at)
      entry = data.merge(EXPIRES_AT_FIELD => asked_at + @cache_ttl, ASKED_AT_FIELD => asked_at)
      @cache.set(@cache_key, JSON.generate(entry), @cache_ttl + KEEP_EXPIRED_SECONDS)
      @entry_time = asked_at
    rescue StandardError => e
      @logger.warn("Failed to cache rules: #{e.message}")
    end

    # The flags and the marker of a rules file. A file with no marker clears the previous one:
    # the rules are replaced, never merged.
    #
    # @return [RuleSet]
    def build_rules(data, error_prefix, asked_at)
      identifier_hash = read_identifier_hash(data)

      RuleSet.new(parse(data["flags"], error_prefix), identifier_hash, asked_at)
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
