# frozen_string_literal: true

module Zenmanage
  module Cache
    # Null (no-op) cache. Every `get` returns `nil`; `set`/`delete`/`clear` are no-ops.
    #
    # Useful for testing or when you want to force fresh API calls on every request.
    #
    # @example
    #   config = Zenmanage::ConfigBuilder.create
    #     .with_environment_token("srv_token")
    #     .with_cache_backend("null")
    #     .build
    class NullCache < Base
      def get(_key)    = nil
      def set(*)       = nil
      def delete(_key) = nil
      def clear        = nil
      def exist?(_key) = false
    end
  end
end
