# frozen_string_literal: true

module Zenmanage
  module Rails
    # Railtie that integrates Zenmanage into Rails automatically.
    #
    # When the gem is loaded in a Rails app, this Railtie:
    # 1. Registers the {Middleware} to make flags available on every request.
    # 2. Includes {ControllerHelpers} into `ActionController::Base`.
    #
    # Configuration is read from `config/initializers/zenmanage.rb` (or anywhere
    # before the app boots). The simplest initializer is:
    #
    # @example config/initializers/zenmanage.rb
    #   Zenmanage.configure do |config|
    #     config.environment_token = ENV["ZENMANAGE_ENVIRONMENT_TOKEN"]
    #   end
    class Railtie < ::Rails::Railtie
      config.zenmanage = ActiveSupport::OrderedOptions.new

      initializer "zenmanage.configure" do |_app|
        # If the user has called Zenmanage.configure, the client is already set.
        # Otherwise try to build one from Rails config or environment variables.
        unless Zenmanage.client_configured?
          begin
            cfg = Zenmanage::ConfigBuilder.from_environment.build
            Zenmanage.client = Zenmanage::Client.new(cfg)
          rescue ConfigurationError => e
            ::Rails.logger.warn("[Zenmanage] Skipping auto-configuration: #{e.message}")
          end
        end
      end

      initializer "zenmanage.middleware" do |app|
        if Zenmanage.client_configured?
          app.middleware.use(
            Zenmanage::Rails::Middleware,
            Zenmanage.client,
          )
        end
      end

      initializer "zenmanage.controller_helpers" do
        ActiveSupport.on_load(:action_controller_base) do
          include Zenmanage::Rails::ControllerHelpers
        end

        ActiveSupport.on_load(:action_controller_api) do
          include Zenmanage::Rails::ControllerHelpers
        end
      end
    end
  end
end
