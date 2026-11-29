# frozen_string_literal: true

require "open3"
require "rbconfig"
require "json"

# Runs rails_app_check.rb, which boots a real Rails app, once per way of configuring it.
RSpec.describe "Zenmanage in a Rails application" do
  def self.boot(scenario, env = {})
    @boots ||= {}
    @boots[scenario] ||= begin
      script = File.expand_path("rails_app_check.rb", __dir__)
      clean = ENV.keys.grep(/\AZENMANAGE_/).to_h { |key| [key, nil] }
      out, status = Open3.capture2e(clean.merge(env).merge("SCENARIO" => scenario), RbConfig.ruby, script)
      line = out.lines.find { |l| l.start_with?("RESULTS ") }
      raise "Rails app failed to boot (#{status}):\n#{out}" unless status.success? && line

      JSON.parse(line.delete_prefix("RESULTS "))
    end
  end

  shared_examples "a working integration" do |token|
    it "configures the client and adds the middleware" do
      expect(app["configured"]).to be(true)
      expect(app["middleware"]).to eq(["Zenmanage::Rails::Middleware"])
    end

    it "evaluates flags for current_user in controllers and views" do
      expect(app["page_member"]).to eq("status" => 200, "body" => "true")
      expect(app["page_other"]).to eq("status" => 200, "body" => "false")
    end

    it "works in ActionController::API" do
      expect(JSON.parse(app["api"]["body"])).to eq("enabled" => false, "configured" => true)
    end

    # as_json is the decoded value of a json flag (the cross-SDK accessor), so Rails
    # renders that: nothing for a boolean flag, but no error either.
    it "doesn't fail when a flag is passed straight to render json" do
      expect(app["rendered_flag"]).to eq("status" => 200, "body" => "{}")
    end

    it "renders contexts, and flags mapped to hashes" do
      expect(app["rendered_context"]["status"]).to eq(200)
      body = JSON.parse(app["rendered_context"]["body"])
      expect(body["context"]).to eq("type" => "user", "identifier" => "u-1")
      expect(body["flags"].map { |flag| flag["key"] }).to eq(["beta"])
    end

    it "sends the Rails client agent with the configured key" do
      agents = app["requests"].map { |r| r["agent"] }.uniq
      keys = app["requests"].reject { |r| r["uri"].include?("cdn.") }.map { |r| r["key"] }.uniq

      expect(agents).to eq(["zenmanage-rails/#{Zenmanage::VERSION}"])
      expect(keys).to eq([token])
    end

    it "refreshes the rules from a signed webhook mounted in the routes" do
      expect(app["webhook"]).to eq("status" => 200, "refetched" => 1)
    end

    it "installs an initializer with the generator" do
      expect(app["generator"]).to be(true)
    end
  end

  describe "configured by an initializer" do
    let(:app) { self.class.superclass.boot("initializer") }

    include_examples "a working integration", "srv_from_initializer"

    it "doesn't warn about missing environment variables" do
      expect(app["log"]).not_to include("Skipping auto-configuration")
    end
  end

  describe "configured by environment variables and config.zenmanage" do
    let(:app) { self.class.superclass.boot("environment", "ZENMANAGE_ENVIRONMENT_TOKEN" => "srv_from_env") }

    include_examples "a working integration", "srv_from_env"

    it "applies config.zenmanage and logs to the Rails logger" do
      expect(app["log"]).to include("TTL: 123s")
    end
  end

  describe "without a token" do
    let(:app) { self.class.boot("unconfigured") }

    it "boots, warns once and answers feature_enabled? with the default" do
      expect(app["configured"]).to be(false)
      expect(app["log"].scan("Skipping auto-configuration").size).to eq(1)
      expect(JSON.parse(app["api"]["body"])).to eq("enabled" => true, "configured" => false)
    end
  end
end
