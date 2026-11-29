# frozen_string_literal: true

require "stringio"

RSpec.describe Zenmanage::Webhook do
  let(:secret) { "whsec_test" }
  let(:body) { '{"event":"flag.updated"}' }
  let(:signature) { "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, body)}" }

  describe ".verify_signature" do
    it "accepts the HMAC-SHA256 of the body" do
      expect(described_class.verify_signature(body, signature, secret)).to be(true)
    end

    [
      ["a different body", -> { described_class.verify_signature("{}", signature, secret) }],
      ["a different secret", -> { described_class.verify_signature(body, signature, "whsec_other") }],
      ["a signature without the prefix", -> { described_class.verify_signature(body, signature[7..], secret) }],
      ["a missing signature", -> { described_class.verify_signature(body, nil, secret) }],
      ["an empty secret", -> { described_class.verify_signature(body, signature, "") }],
      ["a missing secret", -> { described_class.verify_signature(body, signature, nil) }],
    ].each do |description, check|
      it "rejects #{description}" do
        expect(instance_exec(&check)).to be(false)
      end
    end
  end

  describe Zenmanage::Webhook::Endpoint do
    let(:flags) { instance_double(Zenmanage::FlagManager, refresh_rules: nil) }
    let(:client) { instance_double(Zenmanage::Client, flags: flags) }

    subject(:endpoint) { described_class.new(secret: secret, client: client) }

    def env(method: "POST", payload: body, signed: signature)
      {
        "REQUEST_METHOD" => method,
        "rack.input" => StringIO.new(payload),
        "HTTP_X_ZENMANAGE_SIGNATURE" => signed,
      }
    end

    %w[POST PUT PATCH].each do |method|
      it "refreshes the rules for a signed #{method}" do
        status, headers, response = endpoint.call(env(method: method))

        expect(status).to eq(200)
        expect(headers["content-type"]).to eq("application/json")
        expect(JSON.parse(response.first)["message"]).to eq("Flag rules refreshed.")
        expect(flags).to have_received(:refresh_rules)
      end
    end

    it "verifies a body an earlier middleware already read" do
      request = env
      request["rack.input"].read

      expect(endpoint.call(request).first).to eq(200)
    end

    it "rejects a bad signature without refreshing" do
      expect(endpoint.call(env(signed: "sha256=nope")).first).to eq(401)
      expect(flags).not_to have_received(:refresh_rules)
    end

    it "rejects other methods" do
      expect(endpoint.call(env(method: "GET")).first).to eq(405)
    end

    it "rejects a body over the size limit" do
      expect(endpoint.call(env(payload: "x" * (described_class::MAX_BODY_BYTES + 1))).first).to eq(413)
    end

    it "treats a request without a body as unsigned" do
      expect(endpoint.call({ "REQUEST_METHOD" => "POST" }).first).to eq(401)
    end

    it "answers 502 when the rules can't be refreshed, so the delivery is retried" do
      allow(flags).to receive(:refresh_rules).and_raise(Zenmanage::FetchRulesError, "down")

      expect(endpoint.call(env).first).to eq(502)
    end

    it "reads the secret and client from the environment and the global client by default" do
      original = Zenmanage.client
      Zenmanage.client = client
      stub_const("ENV", ENV.to_h.merge("ZENMANAGE_WEBHOOK_SECRET" => secret))

      expect(described_class.new.call(env).first).to eq(200)
    ensure
      Zenmanage.client = original
    end

    it "answers 500 when no secret is configured" do
      stub_const("ENV", ENV.to_h.except("ZENMANAGE_WEBHOOK_SECRET"))

      expect(described_class.new(client: client).call(env).first).to eq(500)
    end

    it "answers 500 when no client is configured" do
      original = Zenmanage.client
      Zenmanage.client = nil

      expect(described_class.new(secret: secret).call(env).first).to eq(500)
    ensure
      Zenmanage.client = original
    end
  end
end
