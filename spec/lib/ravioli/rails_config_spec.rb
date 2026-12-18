# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ravioli::RailsConfig do
  # ActiveSupport keeps load hooks, and the objects they ran on, for the life of the process
  def reset_ravioli_load_hooks
    ActiveSupport.instance_variable_get(:@load_hooks).delete(:ravioli)
    ActiveSupport.instance_variable_get(:@loaded).delete(:ravioli)
  end

  around do |example|
    reset_ravioli_load_hooks
    example.run
  ensure
    reset_ravioli_load_hooks
  end

  describe "the :ravioli load hook" do
    it "lets an app add configuration before Rails.config is built" do
      ActiveSupport.on_load(:ravioli) do
        append(extra: {region: "local"})
        self.overridden = true
      end

      expect(Rails.config.extra.region).to eq("local")
      expect(Rails.config.overridden).to be(true)
    end

    it "freezes what the hook added" do
      ActiveSupport.on_load(:ravioli) { |config| config.append(extra: {region: "local"}) }

      expect { Rails.config.extra.region = "elsewhere" }.to raise_error(FrozenError)
    end

    it "raises when a hook is registered after Rails.config is built" do
      Rails.config

      expect { ActiveSupport.on_load(:ravioli) { self.late = true } }.to raise_error(FrozenError)
    end
  end
end
