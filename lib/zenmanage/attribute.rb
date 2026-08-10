# frozen_string_literal: true

module Zenmanage
  # Represents an attribute value in a context.
  #
  # @example Single value
  #   Zenmanage::Attribute.new("plan", ["pro"])
  #
  # @example Multiple values
  #   Zenmanage::Attribute.new("country", ["US", "CA"])
  class Attribute
    attr_reader :key, :values

    # @param key [String] attribute name (e.g., "plan", "country")
    # @param values [Array<String>] one or more attribute values
    def initialize(key, values = [])
      @key    = key
      @values = Array(values).map(&:to_s)
    end

    # @return [Boolean] whether this attribute has the given key and optional value
    def matches?(attr_key, value = nil)
      return false unless @key == attr_key
      return true  if value.nil?

      @values.include?(value.to_s)
    end

    # @return [Hash]
    def to_h
      {
        "key"    => @key,
        "values" => @values.map { |v| { "value" => v } }
      }
    end

    alias_method :as_json, :to_h

    # @return [String] e.g. `"plan:pro,enterprise"`
    def to_s
      "#{@key}:#{@values.join(",")}"
    end

    # @param data [Hash]
    # @return [Attribute]
    def self.from_hash(data)
      key = data["key"] || data[:key] || ""
      values_raw = data["values"] || data[:values] || []
      values_array = values_raw.is_a?(Array) ? values_raw : [values_raw]
      values = values_array.filter_map do |v|
        case v
        when Hash   then (v["value"] || v[:value])&.to_s
        when String then v
        end
      end
      new(key, values)
    end
  end
end
