# frozen_string_literal: true

require_relative 'lib/zenmanage'

# Create a context
context = Zenmanage::Context.new('user', identifier: 'user-123', name: 'Alice')
puts "Context: #{context.inspect}"
puts "Identifier: #{context.identifier}"

# Create a rule
rule_data = {
  'version' => '1',
  'description' => 'Test rule',
  'position' => 1,
  'criteria' => [
    {
      'selector' => 'context',
      'selectorSubtype' => nil,
      'comparer' => 'in',
      'values' => [
        { 'identifier' => 'user-123', 'type' => 'static' },
        { 'identifier' => 'user-456', 'type' => 'static' },
      ],
    },
  ],
  'value' => { 'version' => '1', 'value' => { 'boolean' => true } },
}

rule = Zenmanage::Rule.from_hash(rule_data)
puts "Rule: #{rule.inspect}"
puts "Rule criteria: #{rule.criteria.inspect}"
puts "Rule criteria comparer: #{rule.criteria.comparer}"
puts "Rule criteria values: #{rule.criteria.values.inspect}"

# Test matching
engine = Zenmanage::RuleEngine.new
result = engine.send(:matches?, rule.criteria, context)
puts "Matches: #{result}"
