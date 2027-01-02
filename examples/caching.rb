# frozen_string_literal: true

# examples/caching.rb
#
# Shows the caching backends: memory, filesystem, null, and Redis (when REDIS_URL is set
# and the redis gem is installed).
#
# Usage:
#   ZENMANAGE_ENVIRONMENT_TOKEN=srv_... ruby examples/caching.rb

require_relative "../lib/zenmanage"
require "tmpdir"

token = ENV.fetch("ZENMANAGE_ENVIRONMENT_TOKEN", "srv_demo_token")

# ── Memory cache (default) ────────────────────────────────────────────────────
puts "=== Memory Cache ==="
memory_config = Zenmanage::ConfigBuilder.create
                                        .with_environment_token(token)
                                        .with_cache_backend("memory")
                                        .with_cache_ttl(3600)
                                        .build

memory_client = Zenmanage::Client.new(memory_config)
puts "Flag: #{memory_client.flags.single("dark-mode", false).enabled?}"
puts "Second call uses cache (no extra HTTP requests)"
puts "Flag: #{memory_client.flags.single("dark-mode", false).enabled?}"

# ── Filesystem cache ─────────────────────────────────────────────────────────
puts "\n=== Filesystem Cache ==="
cache_dir = Dir.mktmpdir("zen_fs_cache_")
fs_config = Zenmanage::ConfigBuilder.create
                                    .with_environment_token(token)
                                    .with_cache_backend("filesystem")
                                    .with_cache_directory(cache_dir)
                                    .with_cache_ttl(3600)
                                    .build

fs_client = Zenmanage::Client.new(fs_config)
puts "Flag (first call):  #{fs_client.flags.single("dark-mode", false).enabled?}"
puts "Cache dir: #{Dir.glob(File.join(cache_dir, "*.zen_cache")).length} file(s)"

# Simulating a second process reading from the same cache:
fs_client2 = Zenmanage::Client.new(fs_config)
puts "Flag (second client from cache): #{fs_client2.flags.single("dark-mode", false).enabled?}"

FileUtils.rm_rf(cache_dir)

# ── Null cache ────────────────────────────────────────────────────────────────
puts "\n=== Null Cache ==="
null_config = Zenmanage::ConfigBuilder.create
                                      .with_environment_token(token)
                                      .with_cache_backend("null")
                                      .with_cache_ttl(0) # fetch the rules on every check
                                      .build

null_client = Zenmanage::Client.new(null_config)
puts "Flag: #{null_client.flags.single("dark-mode", false).enabled?}"
puts "With a null cache and a TTL of 0, every check fetches the rules"

# ── Redis cache ───────────────────────────────────────────────────────────────
if ENV["REDIS_URL"]
  puts "\n=== Redis Cache ==="
  redis_cache = Zenmanage::Cache::RedisCache.new(url: ENV.fetch("REDIS_URL"))
  redis_config = Zenmanage::ConfigBuilder.create
                                         .with_environment_token(token)
                                         .with_cache(redis_cache)
                                         .with_cache_ttl(3600)
                                         .build

  redis_client = Zenmanage::Client.new(redis_config)
  puts "Flag: #{redis_client.flags.single("dark-mode", false).enabled?}"
  puts "Every process that uses this Redis and environment shares the rules"
end
