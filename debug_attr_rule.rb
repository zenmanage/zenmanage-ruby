# frozen_string_literal: true

require_relative 'lib/zenmanage'

# Create context
context = Zenmanage::Context.new('user', identifier: 'u-1')
context.add_attribute(Zenmanage::Attribute.new('plan', %w[pro enterprise]))

puts 'Context:'
puts "  Type: #{context.type}"
puts "  Identifier: #{context.identifier}"
puts "  Attributes: #{context.attributes.inspect}"
puts "  Plan attribute: #{context.attribute('plan').inspect}"

# Create rule
rule_data = {
  'version' => '1',
  'description' => 'Test rule',
  'position' => 1,
  'criteria' => [
    {
      'selector' => 'attribute',
      'selectorSubtype' => 'plan',
      'comparer' => 'equal',
      'values' => [{ 'identifier' => 'pro', 'type' => nil }],
    },
  ],
  'value' => { 'version' => '1', 'value' => { 'boolean' => true } },
}

rule = Zenmanage::Rule.from_hash(rule_data)
puts "\nRule:"
puts "  Criteria selector: #{rule.criteria.selector}"
puts "  Criteria subtype: #{rule.criteria.selector_subtype}"
puts "  Criteria comparer: #{rule.criteria.comparer}"
puts "  Criteria values: #{rule.criteria.values.inspect}"

# Test matching
flag_data = {
  'version' => '1',
  'type' => 'boolean',
  'key' => 'test',
  'name' => 'test',
  'target' => { 'version' => '1', 'value' => { 'boolean' => false } },
  'rules' => [rule_data],
}
flag = Zenmanage::Flag.from_hash(flag_data)

engine = Zenmanage::RuleEngine.new
result = engine.evaluate(flag, context)
puts "\nResult: #{result.inspect}"
