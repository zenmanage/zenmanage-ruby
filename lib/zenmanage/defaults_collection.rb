# frozen_string_literal: true

module Zenmanage
  # Collection of default flag values used when a flag is not found in the API response.
  #
  # @example
  #   defaults = Zenmanage::DefaultsCollection.new
  #     .set("dark-mode", false)
  #     .set("checkout-layout", "classic")
  #     .set("rate-limit", 100)
  #
  #   flags = client.flags.with_defaults(defaults)
  class DefaultsCollection
    # @param defaults [Hash{String => Object}]
    def initialize(defaults = {})
      @defaults = defaults.transform_keys(&:to_s)
    end

    # Build a DefaultsCollection from a Hash.
    #
    # @param hash [Hash{String => Object}]
    # @return [DefaultsCollection]
    def self.from_hash(hash)
      new(hash)
    end

    # Set a default value for a flag key.
    #
    # @param key [String]
    # @param value [Boolean, String, Numeric, Hash, Array]
    # @return [self]
    def set(key, value)
      @defaults[key.to_s] = value
      self
    end

    # Get the default value for a flag key.
    #
    # @param key [String]
    # @return [Object, nil]
    def get(key)
      @defaults[key.to_s]
    end

    # @param key [String]
    # @return [Boolean]
    def has?(key)
      @defaults.key?(key.to_s)
    end

    # @return [Hash{String => Object}]
    def all
      @defaults.dup
    end

    # @return [Hash{String => Object}]
    def to_h
      @defaults.dup
    end

    # Rails serializers pass an options argument.
    #
    # @return [Hash]
    def as_json(*)
      to_h
    end
  end
end
