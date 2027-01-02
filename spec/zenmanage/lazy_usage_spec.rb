# frozen_string_literal: true

RSpec.describe "Usage of the flags from FlagManager#all" do
  subject(:manager) do
    Zenmanage::FlagManager.new(
      api_client: api_client, cache: Zenmanage::Cache::NullCache.new, rule_engine: Zenmanage::RuleEngine.new,
      cache_ttl: 3600
    )
  end

  let(:reports) { Queue.new }
  let(:api_client) do
    sent = reports
    Zenmanage::ApiClient.new(environment_token: "srv_test", api_endpoint: "https://api.example.com").tap do |client|
      allow(client).to receive(:get_rules).and_return(rules)
      # Encoded at once, so that what changes later is not in it. Not a mock, because those lock a
      # Mutex, which a signal handler can't.
      client.define_singleton_method(:report_usage) do |key, context, default|
        sent << [key, context.to_h, default].to_json
      end
    end
  end
  let(:rules) do
    { "version" => "1", "flags" => [{
      "version" => "1", "type" => "string", "key" => "text", "name" => "Text", "rules" => [],
      "target" => { "value" => { "value" => { "string" => "hello" } } }
    }] }
  end

  def text(flags = manager)
    flags.all.find { |flag| flag.key == "text" }
  end

  %i[value enabled? as_bool as_string as_number as_json].each do |read|
    it "reports a flag once when #{read} reads it" do
      flag = text
      2.times { flag.public_send(read) }

      expect(reports.size).to eq(1)
      expect(JSON.parse(reports.pop)).to eq(["text", {}, nil])
    end
  end

  it "reports nothing for anything else" do
    flag = text
    flag.readable_value?
    flag.to_s
    flag.inspect

    expect([flag.key, flag.name, flag.type, flag.version, flag.rules, flag.rollout])
      .to eq(["text", "Text", "string", "1", [], nil])
    expect(flag.to_h).to eq(manager.single("text").to_h).and eq(flag.as_json({}))
    expect(reports.size).to eq(1) # from single
  end

  it "reports once from any thread, for the flag and its copies" do
    flag = text
    Array.new(20) { |n| Thread.new { (n.even? ? flag : flag.dup).as_string } }.each(&:join)
    expect(reports.size).to eq(1)

    text.as_string
    expect(reports.size).to eq(2)
  end

  it "reports a flag read in a signal handler" do
    flag = text
    previous = trap("USR2") { flag.as_string }
    Process.kill("USR2", Process.pid)

    expect(reports.pop(timeout: 5)).to include("text")
  ensure
    trap("USR2", previous || "DEFAULT")
  end

  it "reports nothing for a flag that was stored and read back" do
    stored = Marshal.load(Marshal.dump(text))

    expect(stored.as_string).to eq("hello")
    expect(reports).to be_empty
  end

  it "sends the report that single sends, as it was when all was called" do
    context = Zenmanage::Context.single("user", "u-1", name: "Ada")
    context.add_attribute(Zenmanage::Attribute.new("country", ["CA"]))
    fallback = { "limits" => [1] }
    flags = manager.with_context(context).with_defaults(Zenmanage::DefaultsCollection.new("text" => fallback))
    flags.single("text")
    flag = text(flags)

    context.add_attribute(Zenmanage::Attribute.new("plan", ["pro"]))
    context.attribute("country").values << "US"
    fallback["limits"] << 2
    flag.as_string

    expect(reports.size).to eq(2)
    expect(reports.pop).to eq(reports.pop)
  end

  it "reports a flag made from a default" do
    flags = manager.with_defaults(Zenmanage::DefaultsCollection.new("limit" => 5))

    expect(flags.all.find { |flag| flag.key == "limit" }.as_number).to eq(5)
    expect(JSON.parse(reports.pop)).to eq(["limit", {}, 5])
  end

  it "returns the value when the report fails" do
    allow(api_client).to receive(:report_usage).and_raise("no connection")

    expect(text.as_string).to eq("hello")
  end
end
