# frozen_string_literal: true

# Checks that the repository is ready to release and builds the gem, without publishing
# anything. The Release workflow runs it before every publish, and as the dry run:
#
#   ruby script/release_check.rb
#
# It fails if the CHANGELOG has no section for the version, if the built gem is missing
# files, or if the installed gem doesn't load. It writes the version's release notes to
# pkg/release-notes.md and, in GitHub Actions, sets the `version` and `published`
# outputs.

require "json"
require "net/http"
require "rubygems/package"
require "tmpdir"
require "fileutils"
require "rbconfig"

# The checks, kept apart from the command below so they can be tested.
module ReleaseCheck
  ROOT = File.expand_path("..", __dir__)
  VERSIONS_URL = "https://rubygems.org/api/v1/versions/zenmanage.json"
  REQUIRED_FILES = %w[
    LICENSE README.md CHANGELOG.md
    lib/zenmanage.rb lib/zenmanage/version.rb lib/zenmanage/rails/railtie.rb
    lib/generators/zenmanage/install/install_generator.rb
    lib/generators/zenmanage/install/templates/initializer.rb
  ].freeze

  class Failure < StandardError; end

  module_function

  # The body of the `## [X.Y.Z] - YYYY-MM-DD` section for +version+.
  def release_notes(changelog, version)
    heading = /^## \[#{Regexp.escape(version)}\] - \d{4}-\d{2}-\d{2}[ \t]*$/
    match = heading.match(changelog)
    raise Failure, "CHANGELOG.md has no '## [#{version}] - YYYY-MM-DD' section" unless match

    notes = match.post_match.split(/^## /, 2).first.sub(/^---\s*\z/, "").strip
    raise Failure, "The CHANGELOG.md section for #{version} is empty" if notes.empty?

    notes
  end

  # Whether +version+ is already on RubyGems. Fails rather than guessing when RubyGems
  # can't say.
  #
  # @param response [Net::HTTPResponse] the answer from {VERSIONS_URL}
  def published?(response, version)
    return false if response.is_a?(Net::HTTPNotFound)
    raise Failure, "RubyGems answered HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body).any? { |release| release["number"] == version }
  end

  def verify_files(files)
    missing = REQUIRED_FILES - files
    raise Failure, "The gem is missing: #{missing.join(", ")}" unless missing.empty?
  end

  def build(destination)
    Dir.chdir(ROOT) do
      spec = Gem::Specification.load("zenmanage.gemspec")
      file = Gem::Package.build(spec, true)
      FileUtils.mv(file, destination)
      File.join(destination, File.basename(file))
    end
  end

  # Install the built gem on its own and load it, so a file that's only found in the
  # source tree can't go unnoticed.
  def smoke_test(gem_file, version)
    Dir.mktmpdir do |home|
      env = { "GEM_HOME" => home, "GEM_PATH" => home, "RUBYOPT" => nil, "RUBYLIB" => nil,
              "BUNDLE_GEMFILE" => nil, "BUNDLER_SETUP" => nil }
      run(env, RbConfig.ruby, "-S", "gem", "install", "--local", "--no-document", gem_file)
      run(env, RbConfig.ruby, "-e", <<~RUBY)
        gem "zenmanage", "#{version}"
        require "zenmanage"
        abort "wrong version" unless Zenmanage::VERSION == "#{version}"
        config = Zenmanage::ConfigBuilder.create.with_environment_token("srv_smoke").build
        Zenmanage::Client.new(config).flags
      RUBY
    end
  end

  def run(env, *command)
    # False positive: the command is passed as separate arguments, so no shell parses
    # it, and every argument is built by this script.
    # nosemgrep: ruby.lang.security.dangerous-exec.dangerous-exec, ruby_injection_rule-DangerousExec
    return if system(env, *command, out: File::NULL, chdir: Dir.tmpdir)

    raise Failure, "Command failed: #{command.first(4).join(" ")}"
  end
end

if $PROGRAM_NAME == __FILE__
  require_relative "../lib/zenmanage/version"
  version = Zenmanage::VERSION

  begin
    changelog = File.read(File.join(ReleaseCheck::ROOT, "CHANGELOG.md"), encoding: "UTF-8")
    notes = ReleaseCheck.release_notes(changelog, version)
    destination = File.join(ReleaseCheck::ROOT, "pkg")
    FileUtils.mkdir_p(destination)
    gem_file = ReleaseCheck.build(destination)
    ReleaseCheck.verify_files(Gem::Package.new(gem_file).spec.files)
    ReleaseCheck.smoke_test(gem_file, version)
    File.write(File.join(destination, "release-notes.md"), "#{notes}\n", encoding: "UTF-8")
    published = ReleaseCheck.published?(Net::HTTP.get_response(URI(ReleaseCheck::VERSIONS_URL)), version)
  rescue ReleaseCheck::Failure => e
    abort "Release check failed: #{e.message}"
  end

  puts "zenmanage #{version}: gem built and verified."
  puts published ? "Already on RubyGems; nothing to publish." : "Not on RubyGems yet."
  if (output = ENV.fetch("GITHUB_OUTPUT", nil))
    File.open(output, "a") { |file| file.puts("version=#{version}", "published=#{published}") }
  end
end
