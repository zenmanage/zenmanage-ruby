# frozen_string_literal: true

module Zenmanage
  module Rails
    # Rack middleware that makes a per-request {FlagManager} available on the
    # Rack environment. Controllers and views can use
    # {Zenmanage::Rails::ControllerHelpers} to access it conveniently.
    #
    # The middleware is registered automatically via the {Railtie} when Rails is
    # present. You can also insert it manually:
    #
    # @example Sinatra / plain Rack
    #   use Zenmanage::Rails::Middleware, Zenmanage::Client.new(config)
    class Middleware
      # Key under which the FlagManager is stored in the Rack environment.
      ENV_KEY = "zenmanage.flags"

      # @param app [#call] the next Rack application
      # @param client [Zenmanage::Client] the SDK client to use for flag evaluation
      def initialize(app, client)
        @app    = app
        @client = client
      end

      # @param env [Hash] Rack environment
      def call(env)
        env[ENV_KEY] = @client.flags
        @app.call(env)
      end
    end
  end
end
