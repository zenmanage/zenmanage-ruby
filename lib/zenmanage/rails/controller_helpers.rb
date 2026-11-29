# frozen_string_literal: true

module Zenmanage
  module Rails
    # `zen_flags` and `feature_enabled?` helpers for controllers and views. The
    # {Railtie} includes this in `ActionController::Base` and `ActionController::API`.
    #
    # If the controller has a `current_user`, flags are evaluated for a `user` context
    # built from its `id` and, when it responds to it, `name`. Both are sent to
    # Zenmanage with usage reports. Override the private `zenmanage_context` method to
    # send something else.
    #
    # @example In a controller
    #   class ProductsController < ApplicationController
    #     def show
    #       @use_new_layout = feature_enabled?("new-layout")
    #       @checkout_variant = zen_flags.single("checkout-variant", "control").as_string
    #     end
    #   end
    #
    # @example Choosing the context
    #   class ApplicationController < ActionController::Base
    #     private
    #
    #     def zenmanage_context
    #       return unless current_account
    #
    #       Zenmanage::Context.single("organization", current_account.id.to_s)
    #     end
    #   end
    #
    # @example In a view
    #   <% if feature_enabled?("dark-mode") %>
    #     <%= render "dark_header" %>
    #   <% end %>
    module ControllerHelpers
      def self.included(base)
        base.helper_method :zen_flags, :feature_enabled? if base.respond_to?(:helper_method)
      end

      # Returns a {FlagManager} scoped to the current request.
      # If a Rack middleware has stored a FlagManager in the environment it will
      # be reused; otherwise one is taken from the globally configured client.
      #
      # @return [FlagManager]
      # @raise [ConfigurationError] if no client is configured
      def zen_flags
        @zen_flags ||= begin
          manager = request.env[Middleware::ENV_KEY] || Zenmanage.flags
          context = zenmanage_context
          context ? manager.with_context(context) : manager
        end
      end

      # Whether a boolean flag is on.
      #
      # @param key [String] flag key
      # @param default [Boolean] returned when the flag can't be evaluated
      # @return [Boolean]
      def feature_enabled?(key, default: false)
        zen_flags.single(key, default).enabled?
      rescue Zenmanage::Error
        default
      end

      private

      # The context flags are evaluated against, or nil for none.
      #
      # @return [Zenmanage::Context, nil]
      def zenmanage_context
        return unless respond_to?(:current_user, true)

        user = current_user
        return unless user

        Zenmanage::Context.new(
          "user",
          identifier: user.id.to_s,
          name: user.respond_to?(:name) ? user.name : nil,
        )
      end
    end
  end
end
