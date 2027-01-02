# frozen_string_literal: true

module Zenmanage
  # Orchestrates fetching, caching, and evaluating feature flags.
  #
  # Instances are obtained via {Zenmanage::Client#flags}. The FlagManager is
  # immutable with respect to context and defaults — `with_context` and
  # `with_defaults` return new instances that share the loaded rules, so rules are
  # fetched once per client and a refresh is seen by every manager.
  #
  # @example
  #   flags = client.flags
  #     .with_context(Zenmanage::Context.single("user", current_user.id))
  #
  #   flags.single("dark-mode").enabled?
  class FlagManager
    CACHE_KEY = RuleStore::CACHE_KEY

    # @param api_client [ApiClient]
    # @param cache [Cache::Base]
    # @param rule_engine [RuleEngine]
    # @param cache_ttl [Integer] seconds before the rules are reloaded
    # @param logger [#debug, #info, #warn, #error]
    # @param cache_key [String] where this manager's rules live in the cache
    def initialize(api_client:, cache:, rule_engine:, cache_ttl:, logger: NullLogger.new, cache_key: CACHE_KEY)
      @api_client  = api_client
      @rule_engine = rule_engine
      @store       = RuleStore.new(
        api_client: api_client, cache: cache, cache_ttl: cache_ttl, logger: logger, cache_key: cache_key,
      )
      @logger      = logger
      @context     = Context.new("anonymous")
      @defaults    = DefaultsCollection.new
    end

    # Return all flags evaluated against the current context. Keys that only exist in
    # the {DefaultsCollection} are included with their default value, so a total
    # rule-loading failure returns the configured defaults.
    #
    # A flag whose value for this context is one the SDK can't read is left out, like a
    # missing flag, so its default (if there is one) is listed instead.
    #
    # Reports no usage. Each flag reports it once, when its value is first read, with the
    # context and the default of this call.
    #
    # @return [Array<Flag>]
    def all
      rules = @store.rules
      evaluated = rules.flags.transform_values { |flag| evaluate_flag(flag, rules.identifier_hash) }.compact
      fallbacks = @defaults.all.reject { |key, value| evaluated.key?(key) || value.nil? }

      flags = evaluated.values + fallbacks.map { |key, value| create_flag_from_default(key, value) }
      context = copy_of_context(usage_context)
      flags.map { |flag| reporting_when_read(flag, context) }
    end

    # Return a single flag by key, evaluated against the current context, and report
    # its usage.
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
      key = key.to_s
      rules = @store.rules
      stored = rules.flags[key]
      flag = stored && evaluate_flag(stored, rules.identifier_hash)
      # The default the caller would have fallen back to is recorded on every usage
      # report, not only on the fallback paths.
      fallback = default.nil? ? @defaults.get(key) : default

      raise EvaluationError, not_found_message(key) if flag.nil? && fallback.nil?

      report_usage(key, usage_context, fallback)
      flag || create_flag_from_default(key, fallback)
    end

    # Return a new FlagManager with the given context applied.
    #
    # @param context [Context]
    # @return [FlagManager]
    def with_context(context)
      dup.tap { |copy| copy.context = context }
    end

    # Return a new FlagManager with the given defaults applied.
    #
    # @param defaults [DefaultsCollection]
    # @return [FlagManager]
    def with_defaults(defaults)
      dup.tap { |copy| copy.defaults = defaults }
    end

    # Fetch the rules from the API now, bypassing the cache.
    #
    # @return [void]
    # @raise [FetchRulesError, InvalidRulesError] if they can't be fetched; the rules
    #   already loaded are kept
    def refresh_rules
      @store.refresh!
    end

    # Report that a flag was used. {#single} does this for you.
    #
    # @param key [String]
    # @param context [Context, nil]
    # @param default_value [Boolean, String, Numeric, Hash, Array, nil]
    # @return [Thread, nil] the background thread sending the report
    def report_usage(key, context = nil, default_value = nil)
      @api_client.report_usage(key, context, default_value)
    end

    protected

    attr_writer :context, :defaults

    private

    # A copy of the flag, as it can be the stored one, which every call returns.
    def reporting_when_read(flag, context)
      default = copy_of_default(@defaults.get(flag.key))

      flag.reporting_when_read do
        report_usage(flag.key, context, default)
      rescue StandardError => e
        # A read must not fail because of its report.
        @logger.debug("Failed to report usage for flag '#{flag.key}': #{e.message}")
      end
    end

    # The app can change its context and its defaults before it reads a flag.
    def copy_of_context(context)
      return if context.nil?

      attributes = context.attributes.map { |attribute| Attribute.new(attribute.key, attribute.values.map(&:dup)) }
      Context.new(context.type, name: context.name, identifier: context.identifier, attributes: attributes)
    end

    def copy_of_default(value)
      case value
      when Hash  then value.transform_values { |inner| copy_of_default(inner) }
      when Array then value.map { |inner| copy_of_default(inner) }
      else            value.dup
      end
    end

    def not_found_message(key)
      error = @store.last_error
      error ? "Flag not found: #{key} (rules failed to load: #{error.message})" : "Flag not found: #{key}"
    end

    # The flag as this context is served it, or `nil` when it has no value to serve, or the
    # value the rollout and the rules chose is one the SDK can't read. It is checked after
    # they have chosen it, so an unreadable value takes the flag out only for the contexts
    # served that value.
    #
    # @return [Flag, nil]
    def evaluate_flag(flag, identifier_hash)
      evaluated = select_flag(flag, identifier_hash)
      return nil if evaluated.nil?
      return evaluated if evaluated.readable_value?

      @logger.debug("Flag '#{flag.key}' has a value this SDK can't read for this context; treating it as missing")
      nil
    end

    # @return [Flag, nil] `nil` for a flag whose only published value is in its rollout, for a
    #   context outside it
    def select_flag(flag, identifier_hash)
      target, rules = rollout_selection(flag)
      return nil if target.nil?

      # Evaluate rules against a temporary flag carrying the selected target/rules
      matched_value = match_rules(flag_with(flag, target, rules), identifier_hash)
      return flag_with(flag, target_valued(target, matched_value), rules) if matched_value

      # Return flag with selected target (rollout or original)
      return flag if target.equal?(flag.target)

      flag_with(flag, target, rules)
    end

    # The marker only goes to the engine when the file has one, so an engine written before
    # hashed identifiers keeps working with a file that lists raw ones.
    def match_rules(flag, identifier_hash)
      return @rule_engine.evaluate(flag, @context) if identifier_hash.nil?

      @rule_engine.evaluate(flag, @context, identifier_hash)
    end

    # The target/rules pair to evaluate: the rollout's when the context falls
    # inside the rollout bucket, otherwise the flag's own.
    #
    # @return [Array(Target, Array<Rule>)] the target is `nil` for a flag with no value of
    #   its own, for a context outside its rollout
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

    def usage_context
      return nil if @context.type == "anonymous" &&
                    @context.name.nil? &&
                    @context.identifier.nil? &&
                    @context.attributes.empty?

      @context
    end
  end
end
