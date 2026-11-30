require "rails_helper"

# An account awaiting completion reaches only what completing it needs; every skip of the gate is reviewed
# here. See /docs/developer/joining.
RSpec.describe "Account completion is required" do
  root = Rails.root.join("app/controllers")

  allowed = {
    "account_completions_controller.rb" => "the step itself",
    "sessions_controller.rb" => "destroy only: signing out instead",
    "code_of_conducts_controller.rb" => "the code the step asks them to read"
  }

  it "is skipped only where reviewed" do
    skipping = Dir[root.join("**/*_controller.rb")].select { |path| File.read(path).include?("skip_account_completion_requirement") }

    expect(skipping.map { |path| path.delete_prefix("#{root}/") }).to match_array(allowed.keys)
  end

  it "skips sign-out alone in the sessions controller" do
    expect(File.read(root.join("sessions_controller.rb"))).to include("skip_account_completion_requirement only: :destroy")
  end
end
