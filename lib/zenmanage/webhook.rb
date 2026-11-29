# frozen_string_literal: true

require "openssl"

module Zenmanage
  # Receives Zenmanage environment webhooks, so rule changes apply as soon as they are
  # published instead of when the cache TTL lapses.
  module Webhook
    SIGNATURE_PREFIX = "sha256="

    # Whether +signature+ (the `X-Zenmanage-Signature` header) is the HMAC-SHA256 of
    # +payload+ under the webhook's signing secret.
    #
    # @param payload [String] the raw request body, exactly as received
    # @param signature [String, nil] formatted as `sha256=<hex>`
    # @param secret [String, nil] the signing secret (`whsec_...`)
    # @return [Boolean]
    def self.verify_signature(payload, signature, secret)
      return false if secret.to_s.empty? || !signature.to_s.start_with?(SIGNATURE_PREFIX)

      expected = SIGNATURE_PREFIX + OpenSSL::HMAC.hexdigest("SHA256", secret, payload.to_s)

      OpenSSL.secure_compare(expected, signature.to_s)
    end

    # A Rack app that refreshes the flag rules when it receives a signed webhook.
    #
    # It refreshes the process that handles the request. Other processes pick the change
    # up when their cache TTL lapses.
    #
    # @example config/routes.rb
    #   mount Zenmanage::Webhook::Endpoint.new => "/zenmanage/webhook"
    #
    # @example Sinatra / plain Rack
    #   map "/zenmanage/webhook" do
    #     run Zenmanage::Webhook::Endpoint.new(client: client, secret: ENV["MY_SECRET"])
    #   end
    class Endpoint
      SIGNATURE_ENV_KEY = "HTTP_X_ZENMANAGE_SIGNATURE"
      ALLOWED_METHODS = %w[POST PUT PATCH].freeze
      MAX_BODY_BYTES = 1_048_576

      # @param secret [String, nil] signing secret; defaults to `ZENMANAGE_WEBHOOK_SECRET`
      # @param client [Client, nil] client to refresh; defaults to {Zenmanage.client}
      def initialize(secret: nil, client: nil)
        @secret = secret
        @client = client
      end

      # @param env [Hash] Rack environment
      def call(env)
        return respond(405, "Method not allowed.") unless ALLOWED_METHODS.include?(env["REQUEST_METHOD"])

        secret = @secret || ENV.fetch("ZENMANAGE_WEBHOOK_SECRET", nil)
        return respond(500, "Webhook secret is not configured.") if secret.to_s.empty?

        body = read_body(env["rack.input"])
        return respond(413, "Payload too large.") if body.bytesize > MAX_BODY_BYTES
        return respond(401, "Invalid signature.") unless Webhook.verify_signature(body, env[SIGNATURE_ENV_KEY], secret)

        refresh
      end

      private

      # The signature covers the whole body, so rewind in case an earlier middleware
      # (Rack::MethodOverride, for one) has already read it.
      def read_body(input)
        input.rewind if input.respond_to?(:rewind)
        input&.read(MAX_BODY_BYTES + 1).to_s
      end

      def refresh
        client = @client || Zenmanage.client
        return respond(500, "Zenmanage is not configured.") unless client

        client.flags.refresh_rules
        respond(200, "Flag rules refreshed.")
      rescue Zenmanage::Error
        # A failure status makes Zenmanage retry the delivery.
        respond(502, "Could not refresh flag rules.")
      end

      def respond(status, message)
        [status, { "content-type" => "application/json" }, [%({"message":"#{message}"})]]
      end
    end
  end
end
