# frozen_string_literal: true

require "yaml"

# Guards the rules the workflows encode, which only run on GitHub.
RSpec.describe "GitHub workflows" do
  def workflow(name)
    path = File.expand_path("../.github/workflows/#{name}.yml", __dir__)
    YAML.safe_load_file(path)
  end

  describe "CI" do
    let(:versions) { workflow("ci").dig("jobs", "test", "strategy", "matrix", "ruby-version") }

    it "tests every supported Ruby, from the oldest the gemspec allows" do
      spec = Dir.chdir(File.expand_path("..", __dir__)) { Gem::Specification.load("zenmanage.gemspec") }

      expect(spec.required_ruby_version.to_s).to eq(">= #{versions.first}")
      expect(versions).to eq(["3.2", "3.3", "3.4", "4.0"])
    end
  end

  describe "the jobs that run the specs" do
    it "have a Redis, so the Redis specs can't be skipped" do
      jobs = [workflow("ci").dig("jobs", "test"), workflow("release").dig("jobs", "check")]

      jobs.each do |job|
        tests = job["steps"].find { |step| step["run"] == "bundle exec rake" }

        expect(job.dig("services", "redis", "image")).to start_with("redis:")
        expect(tests["env"]).to eq("ZENMANAGE_TEST_REDIS_URL" => "redis://127.0.0.1:6379/0")
      end
    end
  end

  describe "Dependabot" do
    let(:updates) do
      path = File.expand_path("../.github/dependabot.yml", __dir__)
      YAML.safe_load_file(path).fetch("updates").to_h { |update| [update["package-ecosystem"], update] }
    end

    it "watches the gems and the workflow actions every week" do
      expect(updates.keys).to contain_exactly("bundler", "github-actions")
      expect(updates.values.map { |u| [u["directory"], u.dig("schedule", "interval")] }).to all(eq(["/", "weekly"]))
    end

    it "doesn't propose the versions the Gemfile pins out" do
      gemfile = File.read(File.expand_path("../Gemfile", __dir__), encoding: "UTF-8")
      pins = gemfile.scan(/^gem "([^"]+)", "< ([^"]+)"/).to_h { |name, limit| [name, [">= #{limit}"]] }
      ignored = updates.dig("bundler", "ignore").to_h { |entry| [entry["dependency-name"], entry["versions"]] }

      expect(pins).not_to be_empty
      expect(ignored).to eq(pins)
    end
  end

  describe "Release" do
    let(:publish) { workflow("release").dig("jobs", "publish") }

    def step(name)
      publish.fetch("steps").find { |s| s["name"] == name } || raise("No step named #{name}")
    end

    it "publishes only from main, outside dry runs, once the repository is public" do
      condition = publish.fetch("if").split.join(" ")

      expect(condition).to eq(
        "github.ref == 'refs/heads/main' && " \
        "(github.event_name == 'push' || (github.event_name == 'workflow_dispatch' && !inputs.dry_run)) && " \
        "github.event.repository.private == false && " \
        "(needs.check.outputs.published == 'false' || github.run_attempt > 1)",
      )
    end

    it "runs one publish at a time, never cancelled, after the checks" do
      expect(publish["needs"]).to eq("check")
      expect(publish["concurrency"]).to eq("group" => "release", "cancel-in-progress" => false)
    end

    it "pushes only a version that isn't on RubyGems when the job runs" do
      expect(step("Build and check the gem")["id"]).to eq("release")
      expect(step("Push the gem")["if"]).to eq("steps.release.outputs.published == 'false'")
    end

    it "can finish the GitHub release on a re-run without pushing again" do
      release = step("Tag and create the GitHub release")

      expect(release["if"]).to include("github.run_attempt > 1")
      expect(release["run"]).to include("gh release view")
    end
  end
end
