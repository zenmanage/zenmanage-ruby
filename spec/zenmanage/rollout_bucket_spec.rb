# frozen_string_literal: true

RSpec.describe Zenmanage::RolloutBucket do
  describe '.in_bucket?' do
    # Test vectors derived from the PHP and JavaScript SDKs.
    # CRC32B("test-salt:user-0") = bucket 34 → should be in a 50% bucket
    # CRC32B("test-salt:user-2") = bucket 98 → should NOT be in a 50% bucket
    it 'places user-0 in a 50% rollout' do
      expect(described_class.in_bucket?('test-salt', 'user-0', 50)).to be(true)
    end

    it 'excludes user-2 from a 50% rollout' do
      expect(described_class.in_bucket?('test-salt', 'user-2', 50)).to be(false)
    end

    it 'puts all users in a 100% rollout' do
      %w[user-0 user-1 user-2 user-3 user-99].each do |id|
        expect(described_class.in_bucket?('salt', id, 100)).to be(true)
      end
    end

    it 'puts no users in a 0% rollout' do
      %w[user-0 user-1 user-2 user-3 user-99].each do |id|
        expect(described_class.in_bucket?('salt', id, 0)).to be(false)
      end
    end

    it 'returns false for nil identifier' do
      expect(described_class.in_bucket?('salt', nil, 50)).to be(false)
    end

    it 'returns false for empty identifier' do
      expect(described_class.in_bucket?('salt', '', 50)).to be(false)
    end
  end
end
