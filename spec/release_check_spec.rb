# frozen_string_literal: true

require_relative "../script/release_check"

RSpec.describe ReleaseCheck do
  let(:changelog) do
    <<~MARKDOWN
      # Changelog

      ## [Unreleased]

      ## [1.2.0] - 2026-02-01

      ### Added

      - A thing.

      ## [1.1.0] - 2026-01-01

      - An older thing.
    MARKDOWN
  end

  describe ".release_notes" do
    it "returns only that version's section" do
      expect(described_class.release_notes(changelog, "1.2.0")).to eq("### Added\n\n- A thing.")
    end

    it "returns the last section in the file" do
      expect(described_class.release_notes(changelog, "1.1.0")).to eq("- An older thing.")
    end

    it "fails for a version without a section" do
      expect { described_class.release_notes(changelog, "2.0.0") }
        .to raise_error(described_class::Failure, /no '## \[2.0.0\]/)
    end

    it "fails for a section without a date" do
      expect { described_class.release_notes("## [1.0.0]\n\n- x\n", "1.0.0") }
        .to raise_error(described_class::Failure)
    end

    it "fails for an empty section" do
      expect { described_class.release_notes("## [1.0.0] - 2026-01-01\n\n", "1.0.0") }
        .to raise_error(described_class::Failure, /empty/)
    end

    it "finds the current version in the real changelog" do
      real = File.read(File.join(described_class::ROOT, "CHANGELOG.md"), encoding: "UTF-8")

      expect(described_class.release_notes(real, Zenmanage::VERSION)).not_to be_empty
    end
  end

  describe ".published?" do
    def response(klass, code, body = "")
      instance_double(klass, code: code, body: body).tap do |double|
        allow(double).to receive(:is_a?) { |other| klass <= other }
      end
    end

    it "is false for a gem RubyGems has never seen" do
      expect(described_class.published?(response(Net::HTTPNotFound, "404"), "1.0.0")).to be(false)
    end

    it "is true for a version in the list" do
      found = response(Net::HTTPOK, "200", '[{"number":"1.0.0"}]')

      expect(described_class.published?(found, "1.0.0")).to be(true)
      expect(described_class.published?(found, "1.0.1")).to be(false)
    end

    it "fails when RubyGems can't say" do
      expect { described_class.published?(response(Net::HTTPServiceUnavailable, "503"), "1.0.0") }
        .to raise_error(described_class::Failure, /503/)
    end
  end

  describe ".verify_files" do
    it "accepts the files the gemspec ships" do
      spec = Dir.chdir(described_class::ROOT) { Gem::Specification.load("zenmanage.gemspec") }

      expect { described_class.verify_files(spec.files) }.not_to raise_error
    end

    it "names the files that are missing" do
      expect { described_class.verify_files(described_class::REQUIRED_FILES - ["LICENSE"]) }
        .to raise_error(described_class::Failure, /LICENSE/)
    end
  end

  describe "the version" do
    it "matches the one the gemspec ships" do
      spec = Dir.chdir(described_class::ROOT) { Gem::Specification.load("zenmanage.gemspec") }

      expect(spec.version.to_s).to eq(Zenmanage::VERSION)
    end
  end
end
