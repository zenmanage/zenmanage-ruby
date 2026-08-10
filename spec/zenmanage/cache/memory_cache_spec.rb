# frozen_string_literal: true

RSpec.describe Zenmanage::Cache::MemoryCache do
  subject(:cache) { described_class.new }

  describe '#set and #get' do
    it 'stores and retrieves a value' do
      cache.set('key', 'value')
      expect(cache.get('key')).to eq('value')
    end

    it 'returns nil for missing keys' do
      expect(cache.get('missing')).to be_nil
    end

    it 'returns nil after TTL expires' do
      cache.set('key', 'value', 0)
      sleep(0.01)
      expect(cache.get('key')).to be_nil
    end

    it 'returns value before TTL expires' do
      cache.set('key', 'value', 60)
      expect(cache.get('key')).to eq('value')
    end

    it 'stores without TTL (no expiry)' do
      cache.set('key', 'persistent')
      expect(cache.get('key')).to eq('persistent')
    end
  end

  describe '#delete' do
    it 'removes a key' do
      cache.set('key', 'value')
      cache.delete('key')
      expect(cache.get('key')).to be_nil
    end

    it 'does not raise for missing key' do
      expect { cache.delete('nonexistent') }.not_to raise_error
    end
  end

  describe '#clear' do
    it 'removes all entries' do
      cache.set('a', '1')
      cache.set('b', '2')
      cache.clear
      expect(cache.get('a')).to be_nil
      expect(cache.get('b')).to be_nil
    end
  end

  describe '#exist?' do
    it 'returns true when key is present and valid' do
      cache.set('key', 'value', 60)
      expect(cache.exist?('key')).to be(true)
    end

    it 'returns false when key is absent' do
      expect(cache.exist?('absent')).to be(false)
    end

    it 'returns false when key has expired' do
      cache.set('key', 'value', 0)
      sleep(0.01)
      expect(cache.exist?('key')).to be(false)
    end
  end

  describe 'thread safety' do
    it 'handles concurrent reads and writes without error' do
      threads = 20.times.map do |i|
        Thread.new { cache.set("key-#{i}", "val-#{i}", 60) }
      end
      threads.each(&:join)

      20.times do |i|
        expect(cache.get("key-#{i}")).to eq("val-#{i}")
      end
    end
  end
end
