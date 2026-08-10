# frozen_string_literal: true

RSpec.describe Zenmanage::Cache::NullCache do
  subject(:cache) { described_class.new }

  it 'always returns nil from get' do
    cache.set('key', 'value')
    expect(cache.get('key')).to be_nil
  end

  it 'set does not raise' do
    expect { cache.set('key', 'value', 60) }.not_to raise_error
  end

  it 'delete does not raise' do
    expect { cache.delete('key') }.not_to raise_error
  end

  it 'clear does not raise' do
    expect { cache.clear }.not_to raise_error
  end

  it 'exist? always returns false' do
    cache.set('key', 'value')
    expect(cache.exist?('key')).to be(false)
  end
end
