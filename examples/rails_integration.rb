# frozen_string_literal: true

# examples/rails_integration.rb
#
# Demonstrates how to integrate the Zenmanage SDK into a Rails application.
# In a real app, the following code would be spread across:
#   - config/initializers/zenmanage.rb
#   - app/controllers/application_controller.rb
#   - any view or controller file

# ── config/initializers/zenmanage.rb ─────────────────────────────────────────
# The simplest way is to let the SDK pick up the environment variable automatically:
#
#   # (no code needed — Railtie bootstraps from ZENMANAGE_ENVIRONMENT_TOKEN)
#
# Or configure explicitly:
#
#   Zenmanage.configure do |c|
#     c.environment_token = Rails.application.credentials.zenmanage_token
#     c.cache_ttl         = 900   # 15 minutes
#     c.cache_backend     = "memory"
#   end

# ── app/controllers/application_controller.rb ────────────────────────────────
# The ControllerHelpers concern is included automatically by the Railtie, giving
# you two helpers in every controller and view:
#
#   class ApplicationController < ActionController::Base
#     # zen_flags and feature_enabled? are available here
#   end

# ── app/controllers/products_controller.rb ───────────────────────────────────
# Example controller usage:
#
#   class ProductsController < ApplicationController
#     before_action :set_user_flags
#
#     def show
#       # Boolean check
#       @new_layout_enabled = feature_enabled?("new-product-layout")
#
#       # String variant (A/B test)
#       @checkout_variant = zen_flags.single("checkout-flow", "default").as_string
#
#       # Number flag
#       @max_recommendations = zen_flags.single("max-recommendations", 5).as_number
#     end
#
#     private
#
#     def set_user_flags
#       # Scope flags to the current user
#       ctx = Zenmanage::Context.single("user", current_user.id.to_s, name: current_user.name)
#       @user_flags = zen_flags.with_context(ctx)
#     end
#   end

# ── app/views/products/show.html.erb ─────────────────────────────────────────
# Views also get the helpers when ActionView::Base is included:
#
#   <% if feature_enabled?("promotional-banner") %>
#     <%= render "shared/promo_banner" %>
#   <% end %>

# ── Manual middleware setup (non-Railtie apps) ────────────────────────────────
# If you're not using a Railtie (e.g., Sinatra or plain Rack):
#
#   require "zenmanage"
#
#   config = Zenmanage::ConfigBuilder.create
#     .with_environment_token(ENV["ZENMANAGE_ENVIRONMENT_TOKEN"])
#     .build
#
#   client = Zenmanage::Client.new(config)
#
#   use Zenmanage::Rails::Middleware, client
#
#   # Access in Rack apps:
#   flags = env["zenmanage.flags"]

puts "See inline comments for Rails integration examples."
