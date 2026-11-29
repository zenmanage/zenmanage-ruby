# frozen_string_literal: true

require "rails/generators"

module Zenmanage
  module Generators
    # `bin/rails generate zenmanage:install`
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      desc "Creates config/initializers/zenmanage.rb"

      def create_initializer
        template "initializer.rb", "config/initializers/zenmanage.rb"
      end
    end
  end
end
