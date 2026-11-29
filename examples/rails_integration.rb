# frozen_string_literal: true

# examples/rails_integration.rb
#
# Demonstrates how to integrate the Zenmanage SDK into a Rails application.
# In a real app, the following code would be spread across:
#   - config/initializers/zenmanage.rb
#   - app/controllers/application_controller.rb
#   - any view or controller file

# ── config/initializers/zenmanage.rb ─────────────────────────────────────────
# With ZENMANAGE_ENVIRONMENT_TOKEN set, no code is needed: the Railtie configures
# the gem. To keep settings in your app, run `bin/rails generate zenmanage:install`
# or write:
#
#   Zenmanage.configure do |c|
#     c.environment_token = Rails.application.credentials.zenmanage_environment_token
#     c.cache_ttl         = 900 # 15 minutes
#   end

# ── config/routes.rb ─────────────────────────────────────────────────────────
# Optional: apply changes as soon as they're published. Set ZENMANAGE_WEBHOOK_SECRET.
#
#   mount Zenmanage::Webhook::Endpoint.new => "/zenmanage/webhook"

# ── app/controllers/products_controller.rb ───────────────────────────────────
# `zen_flags` and `feature_enabled?` are available in every controller and view.
# With a `current_user`, flags are evaluated for that user.
#
#   class ProductsController < ApplicationController
#     def show
#       # Boolean check
#       @new_layout = feature_enabled?("new-product-layout")
#
#       # String variant (A/B test)
#       @checkout_variant = zen_flags.single("checkout-flow", "default").as_string
#
#       # Number flag
#       @max_recommendations = zen_flags.single("max-recommendations", 5).as_number
#     end
#   end

# ── app/controllers/application_controller.rb ────────────────────────────────
# Optional: choose what's sent as the context.
#
#   class ApplicationController < ActionController::Base
#     private
#
#     def zenmanage_context
#       return unless current_user
#
#       Zenmanage::Context.single("user", current_user.id.to_s)
#     end
#   end

# ── app/views/products/show.html.erb ─────────────────────────────────────────
#
#   <% if feature_enabled?("promotional-banner") %>
#     <%= render "shared/promo_banner" %>
#   <% end %>

# ── Jobs, mailers and models ─────────────────────────────────────────────────
#
#   Zenmanage.flags.single("new-export", false).enabled?

# ── Sinatra or plain Rack ────────────────────────────────────────────────────
#
#   client = Zenmanage::Client.new(config)
#   use Zenmanage::Rails::Middleware, client
#
#   # In a request:
#   flags = env["zenmanage.flags"]

puts "See inline comments for Rails integration examples."
