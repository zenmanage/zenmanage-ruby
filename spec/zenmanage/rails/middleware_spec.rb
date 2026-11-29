# frozen_string_literal: true

RSpec.describe Zenmanage::Rails::Middleware do
  let(:flag_manager) { instance_double(Zenmanage::FlagManager) }
  let(:client)       { instance_double(Zenmanage::Client, flags: flag_manager) }
  let(:app)          { instance_double(Proc, call: [200, {}, ["OK"]]) }

  subject(:middleware) { described_class.new(app, client) }

  describe "::ENV_KEY" do
    it "is the Rack env key used to store the FlagManager" do
      expect(described_class::ENV_KEY).to eq("zenmanage.flags")
    end
  end

  describe "#call" do
    it "stores a FlagManager from the client under ENV_KEY" do
      captured_env = nil
      passthrough  = lambda { |env|
        captured_env = env
        [200, {}, ["OK"]]
      }
      mw = described_class.new(passthrough, client)

      mw.call({})

      expect(captured_env[described_class::ENV_KEY]).to eq(flag_manager)
    end

    it "delegates to the next Rack app" do
      expect(app).to receive(:call).with(hash_including(described_class::ENV_KEY => flag_manager))
      middleware.call({})
    end

    it "returns the app's response" do
      expect(middleware.call({})).to eq([200, {}, ["OK"]])
    end

    it "preserves existing env entries" do
      captured_env = nil
      passthrough  = lambda { |env|
        captured_env = env
        [200, {}, ["OK"]]
      }
      mw = described_class.new(passthrough, client)

      mw.call("existing.key" => "value")

      expect(captured_env["existing.key"]).to eq("value")
    end
  end

  context "without a client of its own" do
    around do |example|
      original = Zenmanage.client
      example.run
    ensure
      Zenmanage.client = original
    end

    let(:seen) { [] }
    let(:global_middleware) { described_class.new(->(env) { seen << env and [200, {}, []] }) }

    it "uses the global client configured by the time of the request" do
      global_middleware
      Zenmanage.client = client

      global_middleware.call({})

      expect(seen.first[described_class::ENV_KEY]).to eq(flag_manager)
    end

    it "passes the request through when nothing is configured" do
      Zenmanage.client = nil

      global_middleware.call({})

      expect(seen.first).not_to have_key(described_class::ENV_KEY)
    end
  end
end
