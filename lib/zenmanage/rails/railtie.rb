# frozen_string_literal: true

module Zenmanage
  module Rails
    # Configure the global client from `config.zenmanage` and the `ZENMANAGE_*`
    # environment variables, unless the app already called {Zenmanage.configure}.
    #
    # @param options [Hash{Symbol => Object}] settings as {Zenmanage.configure} takes them
    # @raise [NameError] for a setting that doesn't exist
    def self.auto_configure(options)
      return if Zenmanage.client_configured?

      Zenmanage.configure do |config|
        options.each { |name, value| config[name] = value }
      end
    rescue ConfigurationError => e
      ::Rails.logger&.warn("[Zenmanage] Skipping auto-configuration: #{e.message}")
    end

    # Railtie that integrates Zenmanage into Rails automatically.
    #
    # When the gem is loaded in a Rails app, this Railtie:
    # 1. Configures the global client once the app's initializers have run, unless one
    #    of them already called {Zenmanage.configure}.
    # 2. Registers the {Middleware} to make flags available on every request.
    # 3. Includes {ControllerHelpers} into `ActionController::Base` and
    #    `ActionController::API`.
    #
    # Run `bin/rails generate zenmanage:install` for an initializer to start from.
    #
    # @example config/initializers/zenmanage.rb
    #   Zenmanage.configure do |config|
    #     config.environment_token = Rails.application.credentials.zenmanage_environment_token
    #   end
    #
    # @example config/application.rb
    #   config.zenmanage.cache_ttl = 300
    class Railtie < ::Rails::Railtie
      config.zenmanage = ActiveSupport::OrderedOptions.new

      config.after_initialize do |app|
        Zenmanage::Rails.auto_configure(app.config.zenmanage)
      end

      initializer "zenmanage.middleware" do |app|
        app.middleware.use(Zenmanage::Rails::Middleware)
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
