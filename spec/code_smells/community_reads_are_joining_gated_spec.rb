require "rails_helper"

# The two ways around the joining gate, skipping it and reading community records outside WorkspaceScoped,
# each held to a reviewed list. See /docs/developer/joining.
RSpec.describe "Community reads are joining-gated" do
  root = Rails.root.join("app/controllers")

  skips_allowed = {
    "workspaces_controller.rb" => "index, new and create have no community yet",
    "workspaces/joinings_controller.rb" => "the joining steps themselves",
    "workspaces/members_controller.rb" => "destroy only: a new member may still leave"
  }

  outside_reviewed = {
    "application_controller.rb" => "rescues and helpers; reads no community's records",
    "health_controller.rb" => "the health check counts photo keys, no member's view",
    "pending_joins_controller.rb" => "admits through a join link; the community's pages gate what follows",
    "invitation_accepts_controller.rb" => "accepts an invitation; the community's pages gate what follows",
    "workspaces/joins_controller.rb" => "joins through a link; the community's pages gate what follows",
    "operations/workspaces_controller.rb" => "the operator's area, never a member's view",
    "onboarding/workspaces_controller.rb" => "creates the founder's own community, which has no joining steps",
    "homes_controller.rb" => "Your memories: the member's own drafts and memories, and what needs them",
    "mentions_controller.rb" => "gated: only communities whose joining steps are finished",
    "settings/mention_settings_controller.rb" => "the member's own mention setting and each community's name",
    "memory_photos/originals_controller.rb" => "a contributor's own originals only",
    "memory_photos_controller.rb" => "gated: calls joining_unfinished_in? itself",
    "settings/account_deletions_controller.rb" => "the person's own memberships, to find communities they alone own",
    "exits/reflections_controller.rb" => "a former member's own reflection, from their exit page; no longer a member",
    "rich_text_uploads_controller.rb" => "names only the full-storage error; each subclass authorizes its own upload",
    "stored_files/uploads_controller.rb" => "names only the full-storage error; takes the bytes of an upload already allowed"
  }

  def relative(path, root) = path.to_s.delete_prefix("#{root}/")

  it "skips the gate only where reviewed" do
    skipping = Dir[root.join("**/*.rb")].select { |path| File.read(path).include?("skip_before_action :require_finished_joining") }

    expect(skipping.map { |path| relative(path, root) }).to match_array(skips_allowed.keys)
  end

  it "reads community records outside WorkspaceScoped only where reviewed" do
    readers = Dir[root.join("**/*.rb")].reject { |path| path.include?("/concerns/") }.select do |path|
      source = File.read(path)
      source.match?(/\b(Memory|MemoryResource|Comment|Mention|RemovalRequest|Flag|Membership|Workspace)\b/) &&
        !source.include?("include WorkspaceScoped")
    end

    expect(readers.map { |path| relative(path, root) }).to match_array(outside_reviewed.keys)
  end

  it "gates the photos, which are fetched by id from outside any community page" do
    expect(File.read(root.join("memory_photos_controller.rb"))).to include("joining_unfinished_in?")
  end
end
