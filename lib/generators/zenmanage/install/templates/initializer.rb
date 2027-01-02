# frozen_string_literal: true

# Settings left out here come from the ZENMANAGE_* environment variables, so with
# ZENMANAGE_ENVIRONMENT_TOKEN set this file is optional.
Zenmanage.configure do |config|
  # Your environment's server key (it starts with srv_). Keep it out of source control.
  config.environment_token = ENV.fetch("ZENMANAGE_ENVIRONMENT_TOKEN", nil) ||
                             Rails.application.credentials.zenmanage_environment_token

  # How long, in seconds, flag rules are used before they are fetched again.
  # config.cache_ttl = 3600

  # "memory" (default), "filesystem" (shared by processes on one machine) or "null".
  # config.cache_backend = "filesystem"
  # config.cache_directory = Rails.root.join("tmp/cache/zenmanage").to_s

  # Or Redis, shared by processes on several servers. Needs the redis gem in your Gemfile.
  # config.cache = Zenmanage::Cache::RedisCache.new(url: ENV.fetch("REDIS_URL"))

  # config.enable_usage_reporting = true
end

# To apply changes as soon as they are published, add a webhook for this environment in
# Zenmanage, set ZENMANAGE_WEBHOOK_SECRET to its signing secret, and add to config/routes.rb:
#
#   mount Zenmanage::Webhook::Endpoint.new => "/zenmanage/webhook"
