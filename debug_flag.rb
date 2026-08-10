# frozen_string_literal: true

require_relative 'lib/zenmanage'
require_relative 'spec/zenmanage/flag_spec'

# Create a test instance
test_obj = Class.new do
  include RSpec::ExampleGroups::ZenmanageFlag

  def flag_hash(type:, value_key:, value:)
    {
      'version' => '1',
      'type' => type,
      'key' => 'test-flag',
      'name' => 'Test Flag',
      'target' => {
        'version' => '1',
        'expiredAt' => nil,
        'publishedAt' => '2024-01-01T00:00:00Z',
        'scheduledAt' => nil,
        'value' => { 'version' => '1', 'value' => { value_key => value } },
      },
      'rules' => [],
    }
  end
end.new

flag = Zenmanage::Flag.from_hash(test_obj.flag_hash(type: 'string', value_key: 'string', value: ''))
puts "Flag value: #{flag.target.value.inspect}"
puts "Raw value: #{flag.target.value.value.inspect}"
puts "as_bool: #{flag.as_bool}"
puts "enabled?: #{flag.enabled?}"
