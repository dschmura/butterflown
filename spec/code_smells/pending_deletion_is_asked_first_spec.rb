require "rails_helper"

# Skipping the question a pending deletion asks first is held to a reviewed list, so no new controller quietly lets
# someone act on an account they asked to delete. See /docs/developer/leaving.
RSpec.describe "A pending deletion is asked about first" do
  root = Rails.root.join("app/controllers")

  skips_allowed = {
    "deletion_questions_controller.rb" => "the question itself",
    "farewells_controller.rb" => "the goodbye, shown signed out after keeping the deletion going",
    "sessions_controller.rb" => "destroy only: signing out instead of answering"
  }

  it "skips the question only where reviewed" do
    skipping = Dir[root.join("**/*.rb")].select { |path| File.read(path).match?(/^\s*skip_deletion_question\b/) }

    expect(skipping.map { |path| path.delete_prefix("#{root}/") }).to match_array(skips_allowed.keys)
  end

  it "lets signing out past the question, and nothing else sessions do" do
    expect(File.read(root.join("sessions_controller.rb"))).to match(/^\s*skip_deletion_question only: :destroy$/)
  end

  it "asks on every controller through ApplicationController" do
    expect(ApplicationController.ancestors).to include(AsksAboutPendingDeletion)
    expect(ApplicationController._process_action_callbacks.map(&:filter)).to include(:ask_about_pending_deletion)
  end

  it "skips nothing else outside ApplicationController's descendants" do
    raw = Dir[root.join("**/*.rb")].select { |path| File.read(path).include?("skip_before_action :ask_about_pending_deletion") }

    expect(raw.map { |path| path.delete_prefix("#{root}/") }).to eq([ "concerns/asks_about_pending_deletion.rb" ])
  end
end
