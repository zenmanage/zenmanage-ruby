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
      ensure_rules_loaded
      (@flags || []).map { |flag| evaluate_flag(flag) }
    end

    # Return a single flag by key, evaluated against the current context.
    #
    # Priority order when the flag is not found:
    # 1. `default` argument
    # 2. Value from {DefaultsCollection}
    # 3. Raises {EvaluationError}
    #
    # @param key [String]
    # @param default [Boolean, String, Numeric, nil] inline fallback value
    # @return [Flag]
    # @raise [EvaluationError] if the flag is not found and no default is set
    def single(key, default = nil)
      ensure_rules_loaded

      flag = (@flags || []).find { |f| f.key == key }

      if flag
        report_usage(key, usage_context)
        return evaluate_flag(flag)
      end

      # Inline default takes priority over collection
      if !default.nil?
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

    def ensure_rules_loaded
      return if @flags

      @mutex.synchronize do
        return if @flags  # Double-checked locking

        cached = @cache.get(CACHE_KEY)
        if cached
          @logger.debug("Loading rules from cache")
          begin
            data = JSON.parse(cached)
            if data.is_a?(Hash) && data["flags"].is_a?(Array)
              @flags = data["flags"].filter_map do |fd|
                Flag.from_hash(fd)
              rescue => e
                @logger.warn("Failed to parse flag: #{e.message}")
                nil
              end
              return
            end
          rescue JSON::ParserError => e
            @logger.warn("Failed to parse cached rules: #{e.message}")
          end
        end

        load_rules_from_api
      end
    end

    def load_rules_from_api
      @logger.info("Fetching rules from API")
      data   = @api_client.get_rules
      @flags = data["flags"].filter_map do |fd|
        Flag.from_hash(fd)
      rescue => e
        @logger.warn("Failed to parse flag from API: #{e.message}")
        nil
      end

      @cache.set(CACHE_KEY, JSON.generate(data), @cache_ttl)
      @logger.info("Rules cached (#{@flags.length} flags, TTL: #{@cache_ttl}s)")
    end

    def evaluate_flag(flag)
      rollout = flag.rollout
      target  = flag.target
      rules   = flag.rules

      if rollout
        identifier = @context.identifier
        in_bucket  = RolloutBucket.in_bucket?(rollout.salt, identifier, rollout.percentage)

        if in_bucket
          target = rollout.target
          rules  = rollout.rules
        end
      end

      # Build a temporary flag object for rule evaluation with selected target/rules
      eval_flag = Flag.new(
        version: flag.version,
        type:    flag.type,
        key:     flag.key,
        name:    flag.name,
        target:  target,
        rules:   rules
      )

      matched_value = @rule_engine.evaluate(eval_flag, @context)

      if matched_value
        new_target = Target.new(
          version:      target.version,
          expired_at:   target.expired_at,
          published_at: target.published_at,
          scheduled_at: target.scheduled_at,
          value:        RuleValue.new(target.value.version, matched_value)
        )

        return Flag.new(
          version: flag.version,
          type:    flag.type,
          key:     flag.key,
          name:    flag.name,
          target:  new_target,
          rules:   rules
        )
      end

      # Return flag with selected target (rollout or original)
      if target.equal?(flag.target)
        flag
      else
        Flag.new(
          version: flag.version,
          type:    flag.type,
          key:     flag.key,
          name:    flag.name,
          target:  target,
          rules:   rules
        )
      end
    end

    def create_flag_from_default(key, default_value)
      type, wrapped = case default_value
                      when TrueClass, FalseClass then ["boolean", { "boolean" => default_value }]
                      when Integer, Float        then ["number",  { "number"  => default_value }]
                      else                            ["string",  { "string"  => default_value.to_s }]
                      end

      target = Target.new(
        value: RuleValue.new("default", wrapped)
      )

      Flag.new(version: "default", type: type, key: key, name: key, target: target)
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
