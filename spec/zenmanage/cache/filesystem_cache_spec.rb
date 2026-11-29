# frozen_string_literal: true

require "tmpdir"

RSpec.describe Zenmanage::Cache::FilesystemCache do
  let(:tmpdir) { Dir.mktmpdir("zenmanage_test_") }

  subject(:cache) { described_class.new(tmpdir) }

  after { FileUtils.rm_rf(tmpdir) }

  describe "#set and #get" do
    it "stores and retrieves a value" do
      cache.set("key", "value")
      expect(cache.get("key")).to eq("value")
    end

    it "returns nil for missing keys" do
      expect(cache.get("missing")).to be_nil
    end

    it "returns nil after TTL expires" do
      cache.set("key", "value", 0)
      sleep(0.01)
      expect(cache.get("key")).to be_nil
    end

    it "returns value before TTL expires" do
      cache.set("key", "value", 60)
      expect(cache.get("key")).to eq("value")
    end

    it "persists across instances sharing the same directory" do
      cache.set("persistent", "shared")
      another_cache = described_class.new(tmpdir)
      expect(another_cache.get("persistent")).to eq("shared")
    end
  end

  describe "#delete" do
    it "removes the cache file" do
      cache.set("key", "value")
      cache.delete("key")
      expect(cache.get("key")).to be_nil
    end

    it "does not raise for missing key" do
      expect { cache.delete("nonexistent") }.not_to raise_error
    end
  end

  describe "#clear" do
    it "removes all .zen_cache files" do
      cache.set("a", "1")
      cache.set("b", "2")
      cache.clear
      expect(Dir.glob(File.join(tmpdir, "*.zen_cache"))).to be_empty
    end
  end

  describe "#exist?" do
    it "returns true when key is present" do
      cache.set("key", "value", 60)
      expect(cache.exist?("key")).to be(true)
    end

    it "returns false when key is absent" do
      expect(cache.exist?("absent")).to be(false)
    end
  end

  describe "with invalid directory" do
    it "raises CacheError" do
      expect do
        described_class.new("/nonexistent/path/that/cannot/be/created_#{rand(999_999)}")
      end.to raise_error(Zenmanage::CacheError)
    end
  end

  describe "non-ASCII values in a process with a non-UTF-8 locale" do
    it "reads back what it wrote" do
      original = Encoding.default_external
      verbose = $VERBOSE
      $VERBOSE = nil
      Encoding.default_external = Encoding::US_ASCII
      value = JSON.generate("name" => "Caf\u00e9 \u{1F389}")

      Dir.mktmpdir do |dir|
        cache = described_class.new(dir)
        cache.set("rules", value, 60)

        expect(JSON.parse(cache.get("rules"))).to eq("name" => "Caf\u00e9 \u{1F389}")
      end
    ensure
      Encoding.default_external = original
      $VERBOSE = verbose
    end
  end
end
