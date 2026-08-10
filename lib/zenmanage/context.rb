# frozen_string_literal: true

module Zenmanage
  # Evaluation context carrying identity and attributes for rule matching.
  #
  # @example Anonymous context (default)
  #   context = Zenmanage::Context.new("anonymous")
  #
  # @example User context
  #   context = Zenmanage::Context.new("user", name: "Jane Doe", identifier: "user-123")
  #
  # @example Context with attributes
  #   context = Zenmanage::Context.new("user",
  #     identifier: "user-123",
  #     attributes: [Zenmanage::Attribute.new("plan", ["pro"])]
  #   )
  #
  # @example Convenience factory
  #   context = Zenmanage::Context.single("user", "user-123", name: "Jane Doe")
  class Context
    attr_reader :type, :name, :identifier

    # @param type [String] context type (e.g., `"user"`, `"organization"`)
    # @param name [String, nil] display name
    # @param identifier [String, nil] unique identifier used for bucketing and rule matching
    # @param attributes [Array<Attribute>] additional attributes for rule matching
    def initialize(type, name: nil, identifier: nil, attributes: [])
      @type       = type
      @name       = name
      @identifier = identifier
      @attributes = {}
      Array(attributes).each { |attr| add_attribute(attr) }
    end

    # @deprecated Use {#identifier} instead.
    alias_method :id, :identifier

    # Create a simple context with an identifier and optional name.
    #
    # @param type [String]
    # @param identifier [String]
    # @param name [String, nil]
    # @return [Context]
    def self.single(type, identifier, name: nil)
      new(type, identifier: identifier, name: name)
    end

    # Build a Context from a plain Hash (e.g., from cached JSON).
    #
    # @param data [Hash]
    # @return [Context]
    def self.from_hash(data)
      type       = (data["type"] || data[:type] || "user").to_s
      name       = (data["name"] || data[:name])&.to_s
      identifier = (data["identifier"] || data[:identifier])&.to_s

      attrs_data = data["attributes"] || data[:attributes] || []
      attrs = (attrs_data.is_a?(Array) ? attrs_data : [attrs_data]).filter_map do |attr_data|
        next unless attr_data.is_a?(Hash)

        key = attr_data["key"] || attr_data[:key]
        next unless key

        values_raw = attr_data["values"] || attr_data[:values] || []
        values_array = values_raw.is_a?(Array) ? values_raw : [values_raw]
        values = values_array.filter_map do |v|
          case v
          when Hash   then (v["value"] || v[:value])&.to_s
          when String then v
          end
        end

        Attribute.new(key.to_s, values) unless values.empty?
      end

      new(type, name: name, identifier: identifier, attributes: attrs)
    end

    # Add an attribute to the context.
    #
    # @param attribute [Attribute]
    # @return [self]
    def add_attribute(attribute)
      @attributes[attribute.key] = attribute
      self
    end

    # Retrieve an attribute by key.
    #
    # @param key [String]
    # @return [Attribute, nil]
    def attribute(key)
      @attributes[key]
    end

    # @param key [String]
    # @return [Boolean]
    def attribute?(key)
      @attributes.key?(key)
    end

    # @return [Array<Attribute>]
    def attributes
      @attributes.values
    end

    # @return [Hash]
    def to_h
      result = { "type" => @type }
      result["name"]       = @name       if @name
      result["identifier"] = @identifier if @identifier
      result["attributes"] = @attributes.values.map(&:to_h) unless @attributes.empty?
      result
    end

    alias_method :as_json, :to_h

    # @return [String]
    def to_s
      to_h.to_json
    end
  end
end
