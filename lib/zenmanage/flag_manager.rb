# frozen_string_literal: true

require "json"

module Zenmanage
  # Orchestrates fetching, caching, and evaluating feature flags.
  #
  # Instances are obtained via {Zenmanage::Client#flags}. The FlagManager is
  # immutable with respect to context and defaults — `with_context` and
  # `with_defaults` return new instances sharing the underlying API/cache state.
  #
  # @example
  #   flags = client.flags
  #     .with_context(Zenmanage::Context.single("user", current_user.id))
  #
  #   flags.single("dark-mode").enabled?
  class FlagManager
    CACHE_KEY = "zenmanage_rules"

    # @param api_client [ApiClient]
    # @param cache [Cache::Base]
    # @param rule_engine [RuleEngine]
    # @param cache_ttl [Integer]
    # @param logger [#debug, #info, #warn, #error]
    def initialize(api_client:, cache:, rule_engine:, cache_ttl:, logger: NullLogger.new)
      @api_client  = api_client
      @cache       = cache
      @rule_engine = rule_engine
      @cache_ttl   = cache_ttl
      @logger      = logger
      @context     = Context.new("anonymous")
      @defaults    = DefaultsCollection.new
      @flags       = nil
      @mutex       = Mutex.new
    end

    # Return all flags evaluated against the current context.
    #
    # @return [Array<Flag>]
    def all
      load_flags_or_fall_back_to_defaults.map { |flag| evaluate_flag(flag) }
    end

    # Return a single flag by key, evaluated against the current context.
    #
    # Priority order when the flag is not found (including when rule-loading
    # failed outright, e.g. an unreachable environment):
    # 1. `default` argument
    # 2. Value from {DefaultsCollection}
    # 3. Raises {EvaluationError}
    #
    # @param key [String]
    # @param default [Boolean, String, Numeric, Hash, Array, nil] inline fallback value
    # @return [Flag]
    # @raise [EvaluationError] if the flag is not found and no default is set
    def single(key, default = nil)
      flag = load_flags_or_fall_back_to_defaults.find { |f| f.key == key }

      if flag
        # Report the default the caller would have fallen back to as well, so
        # it's recorded on every usage report and not only on the fallback paths
        report_usage(key, usage_context, effective_default(key, default))
        return evaluate_flag(flag)
      end

      # Inline default takes priority over collection
      unless default.nil?
        report_usage(key, usage_context, default)
        return create_flag_from_default(key, default)
      end

      if @defaults.has?(key)
        fallback_default = @defaults.get(key)
        report_usage(key, usage_context, fallback_default)
        return create_flag_from_default(key, fallback_default)
      end

      raise EvaluationError, "Flag not found: #{key}"
    end

    # Return a new FlagManager with the given context applied.
    #
    # @param context [Context]
    # @return [FlagManager]
    def with_context(context)
      clone_with(context: context)
    end

    # Return a new FlagManager with the given defaults applied.
    #
    # @param defaults [DefaultsCollection]
    # @return [FlagManager]
    def with_defaults(defaults)
      clone_with(defaults: defaults)
    end

    # Force a refresh of the rules from the API.
    #
    # @return [void]
    def refresh_rules
      @logger.info("Refreshing rules from API")
      load_rules_from_api
    end

    # @api private
    def report_usage(key, context = nil, default_value = nil)
      @api_client.report_usage(key, context, default_value)
    end

    private

    # Load the current flag set, falling back to an empty array (so callers
    # fall through to their own defaults handling) if rule-loading fails
    # outright — e.g. the environment is totally unreachable (invalid key,
    # network error, etc).
    #
    # @return [Array<Flag>]
    def load_flags_or_fall_back_to_defaults
      ensure_rules_loaded
      @flags || []
    rescue StandardError => e
      @logger.warn("Failed to load rules, falling back to configured defaults: #{e.message}")
      []
    end

    def ensure_rules_loaded
      return if @flags

      @mutex.synchronize do
        return if @flags # Double-checked locking
        return if load_rules_from_cache

        load_rules_from_api
      end
    end

    # @return [Boolean] whether the cache held usable rules
    def load_rules_from_cache
      cached = @cache.get(CACHE_KEY)
      return false unless cached

      @logger.debug("Loading rules from cache")
      data = JSON.parse(cached)
      return false unless data.is_a?(Hash) && data["flags"].is_a?(Array)

      @flags = parse_flags(data["flags"], "Failed to parse flag")
      true
    rescue JSON::ParserError => e
      @logger.warn("Failed to parse cached rules: #{e.message}")
      false
    end

    # Build flags from their payloads, dropping (and logging) any that fail.
    #
    # @return [Array<Flag>]
    def parse_flags(flag_data, error_prefix)
      flag_data.filter_map do |fd|
        Flag.from_hash(fd)
      rescue StandardError => e
        @logger.warn("#{error_prefix}: #{e.message}")
        nil
      end
    end

    def load_rules_from_api
      @logger.info("Fetching rules from API")
      data   = @api_client.get_rules
      @flags = parse_flags(data["flags"], "Failed to parse flag from API")

      @cache.set(CACHE_KEY, JSON.generate(data), @cache_ttl)
      @logger.info("Rules cached (#{@flags.length} flags, TTL: #{@cache_ttl}s)")
    end

    def evaluate_flag(flag)
      target, rules = rollout_selection(flag)

      # Evaluate rules against a temporary flag carrying the selected target/rules
      matched_value = @rule_engine.evaluate(flag_with(flag, target, rules), @context)
      return flag_with(flag, target_valued(target, matched_value), rules) if matched_value

      # Return flag with selected target (rollout or original)
      return flag if target.equal?(flag.target)

      flag_with(flag, target, rules)
    end

    # The target/rules pair to evaluate: the rollout's when the context falls
    # inside the rollout bucket, otherwise the flag's own.
    #
    # @return [Array(Target, Array<Rule>)]
    def rollout_selection(flag)
      rollout   = flag.rollout
      in_bucket = rollout && RolloutBucket.in_bucket?(rollout.salt, @context.identifier, rollout.percentage)

      in_bucket ? [rollout.target, rollout.rules] : [flag.target, flag.rules]
    end

    # Copy +flag+'s identity onto a different target/rules pair.
    #
    # @return [Flag]
    def flag_with(flag, target, rules)
      Flag.new(
        version: flag.version,
        type: flag.type,
        key: flag.key,
        name: flag.name,
        target: target,
        rules: rules,
      )
    end

    # Copy +target+ with the value a matching rule produced.
    #
    # @return [Target]
    def target_valued(target, value)
      Target.new(
        version: target.version,
        expired_at: target.expired_at,
        published_at: target.published_at,
        scheduled_at: target.scheduled_at,
        value: RuleValue.new(target.value.version, value),
      )
    end

    def create_flag_from_default(key, default_value)
      type, wrapped = case default_value
                      when TrueClass, FalseClass then ["boolean", { "boolean" => default_value }]
                      when Integer, Float        then ["number",  { "number"  => default_value }]
                      when Hash, Array           then ["json",    { "json"    => default_value }]
                      else                            ["string",  { "string"  => default_value.to_s }]
                      end

      target = Target.new(
        value: RuleValue.new("default", wrapped),
      )

      Flag.new(version: "default", type: type, key: key, name: key, target: target)
    end

    # The default a lookup for +key+ would fall back to: the inline argument
    # when given, otherwise the {DefaultsCollection} entry (nil if neither).
    #
    # @return [Boolean, String, Numeric, Hash, Array, nil]
    def effective_default(key, default)
      default.nil? ? @defaults.get(key) : default
    end

    def usage_context
      return nil if @context.type == "anonymous" &&
                    @context.name.nil? &&
                    @context.identifier.nil? &&
                    @context.attributes.empty?

      @context
    end

    def clone_with(**overrides)
      copy = self.class.allocate
      copy.instance_variable_set(:@api_client,  @api_client)
      copy.instance_variable_set(:@cache,       @cache)
      copy.instance_variable_set(:@rule_engine, @rule_engine)
      copy.instance_variable_set(:@cache_ttl,   @cache_ttl)
      copy.instance_variable_set(:@logger,      @logger)
      copy.instance_variable_set(:@flags,       @flags)
      copy.instance_variable_set(:@mutex,       @mutex)
      copy.instance_variable_set(:@context,     overrides.fetch(:context, @context))
      copy.instance_variable_set(:@defaults,    overrides.fetch(:defaults, @defaults))
      copy
    end
  end
end
