# frozen_string_literal: true

module Zenmanage
  # Helpers for reading API payloads that may use either String or Symbol keys.
  #
  # Every `.from_hash` constructor in the SDK accepts both, since payloads
  # arrive either parsed from JSON (String keys) or built in Ruby (Symbol keys).
  # Spelling that lookup out inline as `data["k"] || data[:k] || default` adds
  # two branches per field, which is what these helpers collapse.
  #
  # @api private
  module HashAccess
    module_function

    # Read +key+ from +data+, accepting either a String or Symbol key.
    #
    # Falsey values fall through to +default+, matching the
    # `data["k"] || data[:k] || default` idiom these helpers replace.
    #
    # @param data [Hash]
    # @param key [String, Symbol]
    # @param default [Object]
    # @return [Object]
    def value(data, key, default = nil)
      data[key.to_s] || data[key.to_sym] || default
    end

    # Read +key+ and coerce it to a String. Returns +nil+ when the key is
    # absent and no default is given.
    #
    # @return [String, nil]
    def string(data, key, default = nil)
      value(data, key, default)&.to_s
    end

    # Read +key+ and coerce it to an Integer.
    #
    # @return [Integer]
    def integer(data, key, default = 0)
      value(data, key, default).to_i
    end

    # Read +key+ as an Array, wrapping a bare value in one.
    #
    # @return [Array]
    def array(data, key)
      raw = value(data, key, [])
      raw.is_a?(Array) ? raw : [raw]
    end

    # Read +key+, falling back to an empty Hash when absent.
    #
    # @return [Object]
    def hash(data, key)
      value(data, key, {})
    end

    # Extract the String values out of an attribute's +values+ list, which may
    # hold either `{"value" => ...}` hashes or bare strings.
    #
    # @param data [Hash] the attribute hash
    # @return [Array<String>]
    def attribute_values(data)
      array(data, :values).filter_map do |v|
        case v
        when Hash   then string(v, :value)
        when String then v
        end
      end
    end
  end
end
