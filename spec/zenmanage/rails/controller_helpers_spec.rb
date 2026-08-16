# frozen_string_literal: true

RSpec.describe Zenmanage::Rails::ControllerHelpers do
  let(:fake_request_class) do
    Class.new do
      attr_reader :env

      def initialize(env)
        @env = env
      end
    end
  end

  let(:plain_controller_class) do
    Class.new do
      include Zenmanage::Rails::ControllerHelpers

      attr_reader :request

      def initialize(request)
        @request = request
      end
    end
  end

  describe ".included" do
    it "registers helper_method when the base class supports it" do
      registered = []
      klass = Class.new do
        define_singleton_method(:helper_method) { |*names| registered.concat(names) }
        include Zenmanage::Rails::ControllerHelpers
      end

      expect(klass.ancestors).to include(Zenmanage::Rails::ControllerHelpers)
      expect(registered).to contain_exactly(:zen_flags, :feature_enabled?)
    end

    it "does not raise when the base class has no helper_method" do
      expect do
        Class.new { include Zenmanage::Rails::ControllerHelpers }
      end.not_to raise_error
    end
  end

  describe "#zen_flags" do
    let(:flag_manager)     { instance_double(Zenmanage::FlagManager) }
    let(:scoped_manager)   { instance_double(Zenmanage::FlagManager) }
    let(:global_client)    { instance_double(Zenmanage::Client, flags: flag_manager) }

    it "reuses the FlagManager stored in the Rack env by the middleware" do
      request    = fake_request_class.new(Zenmanage::Rails::Middleware::ENV_KEY => flag_manager)
      controller = plain_controller_class.new(request)

      expect(controller.zen_flags).to eq(flag_manager)
    end

    it "falls back to the globally configured client when the env has no FlagManager" do
      allow(Zenmanage).to receive(:client).and_return(global_client)
      request    = fake_request_class.new({})
      controller = plain_controller_class.new(request)

      expect(controller.zen_flags).to eq(flag_manager)
    end

    it "memoizes the FlagManager across calls" do
      allow(Zenmanage).to receive(:client).and_return(global_client)
      request    = fake_request_class.new({})
      controller = plain_controller_class.new(request)

      controller.zen_flags
      controller.zen_flags

      expect(Zenmanage).to have_received(:client).once
    end

    context "when the controller defines current_user" do
      let(:controller_with_user_class) do
        Class.new(plain_controller_class) do
          attr_accessor :current_user_double

          def current_user
            current_user_double
          end
        end
      end

      it "scopes the FlagManager to a user context when current_user responds to :name" do
        user = double("User", id: 42, name: "Jane")
        captured_ctx = nil
        allow(flag_manager).to receive(:with_context) { |ctx|
          captured_ctx = ctx
          scoped_manager
        }

        request    = fake_request_class.new(Zenmanage::Rails::Middleware::ENV_KEY => flag_manager)
        controller = controller_with_user_class.new(request)
        controller.current_user_double = user

        result = controller.zen_flags

        expect(captured_ctx.type).to eq("user")
        expect(captured_ctx.identifier).to eq("42")
        expect(captured_ctx.name).to eq("Jane")
        expect(result).to eq(scoped_manager)
      end

      it "passes a nil name when current_user does not respond to :name" do
        user = double("User", id: 7)
        captured_ctx = nil
        allow(flag_manager).to receive(:with_context) { |ctx|
          captured_ctx = ctx
          scoped_manager
        }

        request    = fake_request_class.new(Zenmanage::Rails::Middleware::ENV_KEY => flag_manager)
        controller = controller_with_user_class.new(request)
        controller.current_user_double = user

        controller.zen_flags

        expect(captured_ctx.name).to be_nil
      end

      it "does not scope the context when current_user is nil" do
        request    = fake_request_class.new(Zenmanage::Rails::Middleware::ENV_KEY => flag_manager)
        controller = controller_with_user_class.new(request)
        controller.current_user_double = nil

        expect(controller.zen_flags).to eq(flag_manager)
      end
    end
  end

  describe "#feature_enabled?" do
    let(:flag_manager) { instance_double(Zenmanage::FlagManager) }

    def controller_for(flag_manager)
      request = fake_request_class.new(Zenmanage::Rails::Middleware::ENV_KEY => flag_manager)
      plain_controller_class.new(request)
    end

    it "returns true when the flag is enabled" do
      flag = instance_double(Zenmanage::Flag, enabled?: true)
      allow(flag_manager).to receive(:single).with("dark-mode", false).and_return(flag)

      expect(controller_for(flag_manager).feature_enabled?("dark-mode")).to be(true)
    end

    it "returns false when the flag is disabled" do
      flag = instance_double(Zenmanage::Flag, enabled?: false)
      allow(flag_manager).to receive(:single).with("dark-mode", false).and_return(flag)

      expect(controller_for(flag_manager).feature_enabled?("dark-mode")).to be(false)
    end

    it "passes through a custom default" do
      flag = instance_double(Zenmanage::Flag, enabled?: true)
      allow(flag_manager).to receive(:single).with("beta", true).and_return(flag)

      controller_for(flag_manager).feature_enabled?("beta", default: true)
    end

    it "returns the default when evaluation raises EvaluationError" do
      allow(flag_manager).to receive(:single).and_raise(Zenmanage::EvaluationError, "boom")

      expect(controller_for(flag_manager).feature_enabled?("missing", default: true)).to be(true)
    end
  end
end
