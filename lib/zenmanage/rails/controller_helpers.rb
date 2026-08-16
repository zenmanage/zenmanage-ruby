# frozen_string_literal: true

module Zenmanage
  module Rails
    # `ActiveSupport::Concern` that adds `zen_flags` and `feature_enabled?` helpers
    # to ActionController::Base (and therefore to all controllers).
    #
    # @example In a controller
    #   class ProductsController < ApplicationController
    #     def show
    #       @use_new_layout = feature_enabled?("new-layout")
    #       @checkout_variant = zen_flags.single("checkout-variant").as_string
    #     end
    #   end
    #
    # @example In a view (when ViewHelpers is included)
    #   <% if feature_enabled?("dark-mode") %>
    #     <%= render "dark_header" %>
    #   <% end %>
    module ControllerHelpers
      def self.included(base)
        base.helper_method :zen_flags, :feature_enabled? if base.respond_to?(:helper_method)
      end

      # Returns a {FlagManager} scoped to the current request.
      # If a Rack middleware has stored a FlagManager in the environment it will
      # be reused; otherwise a fresh one is taken from the globally configured client.
      #
      # @return [FlagManager]
      def zen_flags
        @zen_flags ||= begin
          manager = request.env[Middleware::ENV_KEY] || Zenmanage.client.flags
          if respond_to?(:current_user, true) && current_user
            user = current_user
            ctx = Zenmanage::Context.new(
              "user",
              identifier: user.id.to_s,
              name: user.respond_to?(:name) ? user.name : nil,
            )
            manager = manager.with_context(ctx)
          end
          manager
        end
      end

      # Convenience helper to check if a boolean flag is enabled.
      #
      # @param key [String] flag key
      # @param default [Boolean] fallback when the flag is not found
      # @return [Boolean]
      def feature_enabled?(key, default: false)
        zen_flags.single(key, default).enabled?
      rescue EvaluationError
        default
      end
    end
  end
end
