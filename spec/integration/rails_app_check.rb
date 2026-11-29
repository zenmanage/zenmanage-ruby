# frozen_string_literal: true

# Boots a real Rails application with the gem and prints what happened as JSON.
# rails_app_spec.rb runs this in its own process, so that loading Rails can't leak into
# the plain Ruby specs.
#
# SCENARIO is "initializer" (the app calls Zenmanage.configure), "environment" (only
# environment variables) or "unconfigured".

require "bundler/setup"
require "rails"
require "action_controller/railtie"
require "zenmanage"
require "webmock"
require "json"
require "logger"
require "stringio"
require "tmpdir"
require "fileutils"

include WebMock::API # rubocop:disable Style/MixinUsage

WebMock.enable!
WebMock.disable_net_connect!

SCENARIO = ENV.fetch("SCENARIO")
LOG = StringIO.new
REQUESTS = [] # rubocop:disable Style/MutableConstant

WebMock.after_request do |request, _response|
  REQUESTS << { "uri" => request.uri.to_s, "agent" => request.headers["X-Zen-Client-Agent"],
                "key" => request.headers["X-Zen-Api-Key"], "context" => request.headers["X-Zen-Context"] }
end

def boolean_flag(key, rules: [])
  { "version" => "1", "type" => "boolean", "key" => key, "name" => key,
    "target" => { "value" => { "value" => { "boolean" => false } } }, "rules" => rules }
end

def user_rule(identifier)
  { "position" => 1, "value" => { "value" => { "boolean" => true } },
    "criteria" => { "selector" => "context", "comparer" => "equal",
                    "values" => [{ "identifier" => identifier, "type" => "user" }] } }
end

stub_request(:get, "https://api.zenmanage.com/v1/flag-json")
  .to_return(body: { "data" => { "cdn" => "https://cdn.example.com", "path" => "/rules.json" } }.to_json)
stub_request(:get, "https://cdn.example.com/rules.json")
  .to_return(body: { "version" => "1", "flags" => [boolean_flag("beta", rules: [user_rule("42")])] }.to_json)
stub_request(:post, %r{https://api\.zenmanage\.com/v1/flags/.*/usage}).to_return(status: 200)

# A real view, so the helper is exercised the way an app's templates call it.
APP_ROOT = Dir.mktmpdir
FileUtils.mkdir_p(File.join(APP_ROOT, "app/views/pages"))
File.write(File.join(APP_ROOT, "app/views/pages/show.html.erb"), "<%= feature_enabled?('beta') %>")

# False positive: this is the Rails application itself, not a model, so there are no
# attributes to protect from mass assignment.
# nosemgrep: ruby.lang.security.model-attributes-attr-accessible.model-attributes-attr-accessible
class DummyApp < Rails::Application
  config.root = APP_ROOT
  config.eager_load = false
  config.logger = Logger.new(LOG)
  config.secret_key_base = "x" * 64
  config.hosts.clear
  config.zenmanage.cache_ttl = 123

  if SCENARIO == "initializer"
    initializer "dummy.zenmanage", after: :load_config_initializers do
      Zenmanage.configure { |c| c.environment_token = "srv_from_initializer" }
    end
  end
end

User = Struct.new(:id, :name)

class PagesController < ActionController::Base
  protect_from_forgery with: :exception

  def show; end

  private

  def current_user
    User.new(request.headers["X-User"], "Jane") if request.headers["X-User"]
  end
end

class ApiPagesController < ActionController::API
  def show
    render json: {
      enabled: feature_enabled?("beta", default: true),
      configured: Zenmanage.client_configured?,
    }
  end

  def rendered_flag
    render json: zen_flags.single("beta")
  end

  def rendered_context
    render json: { context: Zenmanage::Context.single("user", "u-1"), flags: zen_flags.all.map(&:to_h) }
  end
end

DummyApp.initialize!
DummyApp.routes.draw do
  get "/page" => "pages#show"
  get "/api" => "api_pages#show"
  get "/flag" => "api_pages#rendered_flag"
  get "/context" => "api_pages#rendered_context"
  mount Zenmanage::Webhook::Endpoint.new(secret: "whsec_test") => "/zenmanage/webhook"
end

def get(path, headers = {})
  response = Rack::MockRequest.new(Rails.application).get(path, headers)
  { "status" => response.status, "body" => response.body }
end

results = {
  "configured" => Zenmanage.client_configured?,
  "middleware" => Rails.application.middleware.map(&:inspect).grep(/Zenmanage/),
  "api" => get("/api"),
}

if Zenmanage.client_configured?
  results["page_member"] = get("/page", "HTTP_X_USER" => "42")
  results["page_other"] = get("/page", "HTTP_X_USER" => "7")
  results["rendered_flag"] = get("/flag")
  results["rendered_context"] = get("/context")

  payload = '{"event":"flag.updated"}'
  signature = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", "whsec_test", payload)}"
  before = REQUESTS.count { |r| r["uri"].end_with?("/v1/flag-json") }
  response = Rack::MockRequest.new(Rails.application).post(
    "/zenmanage/webhook",
    "HTTP_X_ZENMANAGE_SIGNATURE" => signature, :input => payload, "CONTENT_TYPE" => "application/json",
  )
  results["webhook"] = {
    "status" => response.status,
    "refetched" => REQUESTS.count { |r| r["uri"].end_with?("/v1/flag-json") } - before,
  }

  require "rails/generators"
  Rails::Generators.invoke("zenmanage:install", [], destination_root: Rails.root.to_s)
  initializer = Rails.root.join("config/initializers/zenmanage.rb")
  results["generator"] = initializer.exist? && RubyVM::InstructionSequence.compile(initializer.read) ? true : false
end

Thread.list.reject { |t| t == Thread.current }.each { |t| t.join(2) }

results["requests"] = REQUESTS
results["log"] = LOG.string
puts "RESULTS #{results.to_json}"
