# frozen_string_literal: true

RSpec.describe Zenmanage::ApiClient do
  let(:token)   { "srv_test_token" }
  let(:api_url) { "https://api.zenmanage.com" }
  let(:cdn_url) { "https://cdn.example.com" }
  let(:cdn_path) { "/flags/test-token/rules.json" }

  subject(:client) do
    described_class.new(
      environment_token: token,
      api_endpoint: api_url,
    )
  end

  describe "#get_rules" do
    context "on success" do
      before do
        stub_request(:get, "#{api_url}/v1/flag-json")
          .to_return(
            status: 200,
            body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json,
            headers: { "Content-Type" => "application/json" },
          )

        stub_request(:get, "#{cdn_url}#{cdn_path}")
          .to_return(
            status: 200,
            body: { "version" => "1", "flags" => [] }.to_json,
            headers: { "Content-Type" => "application/json" },
          )
      end

      it "returns parsed rules" do
        rules = client.get_rules
        expect(rules).to be_a(Hash)
        expect(rules["flags"]).to be_an(Array)
      end
    end

    context "when metadata endpoint returns an error" do
      before do
        stub_request(:get, "#{api_url}/v1/flag-json")
          .to_return(status: 500, body: "Internal Server Error")
      end

      it "raises FetchRulesError after retries" do
        expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError, /HTTP 500/)
      end
    end

    context "when CDN endpoint returns an error" do
      before do
        stub_request(:get, "#{api_url}/v1/flag-json")
          .to_return(
            status: 200,
            body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json,
            headers: { "Content-Type" => "application/json" },
          )

        stub_request(:get, "#{cdn_url}#{cdn_path}")
          .to_return(status: 404, body: "Not Found")
      end

      it "raises FetchRulesError after retries" do
        expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError)
      end
    end

    context "when CDN returns invalid JSON" do
      before do
        stub_request(:get, "#{api_url}/v1/flag-json")
          .to_return(
            status: 200,
            body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json,
            headers: { "Content-Type" => "application/json" },
          )

        stub_request(:get, "#{cdn_url}#{cdn_path}")
          .to_return(status: 200, body: "not-json")
      end

      it "raises FetchRulesError" do
        expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError)
      end
    end

    context "when metadata response is missing fields" do
      before do
        stub_request(:get, "#{api_url}/v1/flag-json")
          .to_return(
            status: 200,
            body: { "data" => {} }.to_json,
            headers: { "Content-Type" => "application/json" },
          )
      end

      it "raises InvalidRulesError" do
        expect { client.get_rules }.to raise_error(Zenmanage::InvalidRulesError)
      end
    end

    it "sends the correct headers" do
      stub_request(:get, "#{api_url}/v1/flag-json")
        .with(headers: { "X-ZEN-API-Key" => token })
        .to_return(
          status: 200,
          body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json,
          headers: { "Content-Type" => "application/json" },
        )

      stub_request(:get, "#{cdn_url}#{cdn_path}")
        .to_return(
          status: 200,
          body: { "version" => "1", "flags" => [] }.to_json,
          headers: { "Content-Type" => "application/json" },
        )

      client.get_rules
      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json")
        .with(headers: { "X-ZEN-API-Key" => token })
    end
  end

  describe "which failed rules requests #get_rules retries" do
    let(:metadata_url) { "#{api_url}/v1/flag-json" }
    let(:rules_url) { "#{cdn_url}#{cdn_path}" }
    let(:metadata) { { status: 200, body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json } }

    before { stub_const("Zenmanage::ApiClient::RETRY_DELAY_SECONDS", 0) }

    [401, 403, 404].each do |status|
      it "doesn't retry a #{status} from the API" do
        stub_request(:get, metadata_url).to_return(status: status)

        expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError, /HTTP #{status}/)
        expect(a_request(:get, metadata_url)).to have_been_made.once
      end

      it "doesn't retry a #{status} from the CDN" do
        stub_request(:get, metadata_url).to_return(metadata)
        stub_request(:get, rules_url).to_return(status: status)

        expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError, /HTTP #{status}/)
        expect(a_request(:get, metadata_url)).to have_been_made.once
        expect(a_request(:get, rules_url)).to have_been_made.once
      end
    end

    [429, 500, 503].each do |status|
      it "makes 3 attempts when the API answers #{status}" do
        stub_request(:get, metadata_url).to_return(status: status)

        expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError, /after 3 attempts: HTTP #{status}/)
        expect(a_request(:get, metadata_url)).to have_been_made.times(3)
      end
    end

    it "stops at a rejection that follows a failure it retried" do
      stub_request(:get, metadata_url).to_return({ status: 500 }, { status: 401 })

      expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError, /HTTP 401/)
      expect(a_request(:get, metadata_url)).to have_been_made.twice
    end
  end

  describe "#report_usage" do
    it "sends a POST request to the usage endpoint" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/my-flag/usage")
                   .to_return(status: 200, body: "")

      client.report_usage("my-flag").join

      expect(usage_stub).to have_been_requested
    end

    it "returns to the caller without waiting for the API to answer" do
      release = Queue.new
      stub_request(:post, "#{api_url}/v1/flags/slow-flag/usage").to_return do
        release.pop
        { status: 200, body: "" }
      end

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      thread = client.report_usage("slow-flag")
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(elapsed).to be < 1
      expect(thread).to be_alive
    ensure
      release << :go
      thread&.join
    end

    it "does not raise when usage request fails" do
      stub_request(:post, "#{api_url}/v1/flags/failing-flag/usage")
        .to_return(status: 500, body: "Error")

      thread = nil
      expect { thread = client.report_usage("failing-flag") }.not_to raise_error
      thread.join
    end

    it "sends the default value header" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/new-ui/usage")
                   .to_return(status: 200, body: "")

      client.report_usage("new-ui", nil, true).join

      expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"new-ui":true}' })).to have_been_requested
    end

    it "sends a non-boolean default value header" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/num-flag/usage")
                   .to_return(status: 200, body: "")

      client.report_usage("num-flag", nil, 42).join

      expect(usage_stub.with(headers: { "X-ZEN-Default-Value" => '{"num-flag":42}' })).to have_been_requested
    end

    it "omits the default value header when not provided" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/new-ui/usage")
                   .to_return(status: 200, body: "")

      client.report_usage("new-ui").join

      expect(usage_stub.with { |req| !req.headers.key?("X-ZEN-Default-Value") }).to have_been_requested
    end

    it "sends both context and default value headers" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/num-flag/usage")
                   .to_return(status: 200, body: "")

      client.report_usage("num-flag", Zenmanage::Context.single("user", "u-1"), 42).join

      expect(usage_stub.with(headers: {
                               "X-ZEN-Default-Value" => '{"num-flag":42}',
                               "X-ZEN-Context" => /.+/,
                             })).to have_been_requested
    end

    it "skips the default value header when serialization fails, without dropping the request" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/new-ui/usage")
                   .to_return(status: 200, body: "")

      unserializable = {}
      unserializable["self"] = unserializable # triggers JSON::NestingError

      client.report_usage("new-ui", nil, unserializable).join

      expect(usage_stub.with { |req| !req.headers.key?("X-ZEN-Default-Value") }).to have_been_requested
    end

    it "retries a transient network error and eventually succeeds" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/flaky-flag/usage")
                   .to_raise(Net::OpenTimeout)
                   .then
                   .to_return(status: 200, body: "")

      client.report_usage("flaky-flag").join

      expect(usage_stub).to have_been_requested.times(2)
    end

    it "does not retry a non-transient error, avoiding a duplicate request" do
      usage_stub = stub_request(:post, "#{api_url}/v1/flags/buggy-flag/usage")
                   .to_raise(RuntimeError.new("boom"))

      client.report_usage("buggy-flag").join

      expect(usage_stub).to have_been_requested.times(1)
    end
  end

  describe "identifying the SDK" do
    def stub_rules
      stub_request(:get, "#{api_url}/v1/flag-json")
        .to_return(status: 200, body: { "data" => { "cdn" => cdn_url, "path" => cdn_path } }.to_json)
      stub_request(:get, "#{cdn_url}#{cdn_path}")
        .to_return(status: 200, body: { "version" => "1", "flags" => [] }.to_json)
    end

    let(:agent) { "zenmanage-ruby/#{Zenmanage::VERSION}" }

    it "sends the Ruby client agent and the gem version without Rails" do
      stub_rules
      client.get_rules

      expect(WebMock).to have_requested(:get, "#{api_url}/v1/flag-json")
        .with(headers: { "X-ZEN-Client-Agent" => agent })
    end

    # Inside the Zenmanage module the bare constant `Rails` is Zenmanage::Rails.
    it "doesn't mistake its own Zenmanage::Rails module for Rails" do
      expect(defined?(Zenmanage::Rails)).to eq("constant")
      expect(client.send(:base_headers)["X-ZEN-CLIENT-AGENT"]).to eq(agent)
    end

    it "sends the Rails client agent when Rails is loaded" do
      stub_const("Rails::Railtie", Class.new)

      expect(client.send(:base_headers)["X-ZEN-CLIENT-AGENT"]).to eq("zenmanage-rails/#{Zenmanage::VERSION}")
    end

    it "sends overrides for both the agent and the version" do
      custom = described_class.new(environment_token: token, client_agent: "my-wrapper", sdk_version: "9.9.9")

      expect(custom.send(:base_headers)["X-ZEN-CLIENT-AGENT"]).to eq("my-wrapper/9.9.9")
    end

    it "tells the CDN which SDK is asking without sending it the API key" do
      stub_rules
      client.get_rules

      expect(WebMock).to(have_requested(:get, "#{cdn_url}#{cdn_path}").with do |request|
        request.headers["X-Zen-Client-Agent"] == agent && !request.headers.key?("X-Zen-Api-Key")
      end)
    end
  end

  describe "a CDN URL that isn't HTTPS" do
    it "is refused" do
      stub_request(:get, "#{api_url}/v1/flag-json")
        .to_return(status: 200, body: { "data" => { "cdn" => "http://cdn.example.com", "path" => cdn_path } }.to_json)

      expect { client.get_rules }.to raise_error(Zenmanage::InvalidRulesError, /HTTPS/)
    end
  end

  describe "an API that accepts a connection and never answers" do
    require "socket"

    let(:server)      { TCPServer.new("127.0.0.1", 0) }
    let(:connections) { [] }
    let(:accepter) do
      Thread.new do
        loop { connections << server.accept }
      rescue IOError
        nil
      end
    end

    subject(:client) do
      described_class.new(environment_token: token, api_endpoint: "http://127.0.0.1:#{server.addr[1]}")
    end

    before do
      WebMock.allow_net_connect!
      stub_const("Zenmanage::ApiClient::HTTP_TIMEOUT", 0.2)
      stub_const("Zenmanage::ApiClient::RETRY_DELAY_SECONDS", 0)
      accepter
    end

    after do
      accepter.kill
      connections.each(&:close)
      server.close
      WebMock.disable_net_connect!
    end

    it "sends one request for each attempt, so the caller waits 3 timeouts and not 6" do
      expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError, /after 3 attempts/)

      expect(connections.length).to eq(Zenmanage::ApiClient::MAX_RETRIES)
    end
  end

  describe "the HTTP connections" do
    def connection_for(path)
      http = nil
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        http = original.call(*args)
      end
      yield
      expect(http).not_to be_nil, "no connection was opened for #{path}"
      http
    end

    it "never resends a request on its own, so retries are only the SDK's" do
      stub_request(:get, "#{api_url}/v1/flag-json").to_return(status: 500)

      http = connection_for("/v1/flag-json") { expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError) }

      expect(http.max_retries).to eq(0)
    end

    it "gives a rules request 10 seconds" do
      stub_request(:get, "#{api_url}/v1/flag-json").to_return(status: 500)

      http = connection_for("/v1/flag-json") { expect { client.get_rules }.to raise_error(Zenmanage::FetchRulesError) }

      expect([http.open_timeout, http.read_timeout]).to eq([10, 10])
    end

    it "gives a usage report 5 seconds" do
      stub_request(:post, "#{api_url}/v1/flags/new-ui/usage").to_return(status: 200)

      http = connection_for("usage") { client.report_usage("new-ui").join }

      expect([http.open_timeout, http.read_timeout, http.max_retries]).to eq([5, 5, 0])
    end
  end

  describe "usage report results" do
    let(:logger) { instance_double(Logger, debug: nil, info: nil, warn: nil, error: nil) }

    subject(:client) { described_class.new(environment_token: token, api_endpoint: api_url, logger: logger) }

    it "returns the API's response from the reporting thread" do
      stub_request(:post, "#{api_url}/v1/flags/my-flag/usage").to_return(status: 200)

      expect(client.report_usage("my-flag").value.code).to eq("200")
    end

    it "warns about a rejected report and doesn't resend it" do
      usage = stub_request(:post, "#{api_url}/v1/flags/my-flag/usage").to_return(status: 403)

      expect(client.report_usage("my-flag").value.code).to eq("403")
      expect(logger).to have_received(:warn).with(/rejected: HTTP 403/)
      expect(usage).to have_been_requested.once
    end

    it "escapes non-ASCII text in headers" do
      usage = stub_request(:post, "#{api_url}/v1/flags/my-flag/usage").to_return(status: 200)

      client.report_usage("my-flag", Zenmanage::Context.single("user", "u-1", name: "José 🎉"), "né").join

      expect(usage.with do |request|
        request.headers.values_at("X-Zen-Context", "X-Zen-Default-Value").all?(&:ascii_only?) &&
          JSON.parse(request.headers["X-Zen-Context"])["name"] == "José 🎉"
      end).to have_been_requested
    end
  end
end
