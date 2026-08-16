# frozen_string_literal: true

RSpec.describe Zenmanage::Cache::Base do
  subject(:cache) { described_class.new }

  describe "#get" do
    it "raises NotImplementedError" do
      expect { cache.get("key") }.to raise_error(NotImplementedError, /get not implemented/)
    end
  end

  describe "#set" do
    it "raises NotImplementedError" do
      expect { cache.set("key", "value") }.to raise_error(NotImplementedError, /set not implemented/)
    end
  end

  describe "#delete" do
    it "raises NotImplementedError" do
      expect { cache.delete("key") }.to raise_error(NotImplementedError, /delete not implemented/)
    end
  end

  describe "#clear" do
    it "raises NotImplementedError" do
      expect { cache.clear }.to raise_error(NotImplementedError, /clear not implemented/)
    end
  end

  describe "#exist?" do
    it "returns false when #get returns nil" do
      allow(cache).to receive(:get).and_return(nil)
      expect(cache.exist?("key")).to be(false)
    end

    it "returns true when #get returns a value" do
      allow(cache).to receive(:get).and_return("cached-value")
      expect(cache.exist?("key")).to be(true)
    end
  end
end
