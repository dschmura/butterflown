require "rails_helper"

RSpec.describe WorkspaceCapacitySweepJob, type: :job do
  include ActiveJob::TestHelper

  before do
    Noticed::Notification.delete_all
    Noticed::Event.delete_all
    clear_enqueued_jobs
  end

  def add_owner(workspace)
    role = Role.find_or_create_by!(slug: "owner", workspace_id: nil) do |r|
      r.name = "Owner"
      r.permissions = { manage_workspace: true, manage_members: true, manage_projects: true, manage_settings: true }
    end
    create(:membership, user: create(:user), workspace: workspace, role: role).user
  end

  def add_members(workspace, count)
    count.times { create(:membership, user: create(:user), workspace: workspace) }
  end

  # 4 of 5 seats kept: the 80% threshold exactly.
  def workspace_at_threshold
    create(:workspace, max_members: 5).tap do |workspace|
      add_owner(workspace)
      add_members(workspace, 3)
    end
  end

  def capacity_events
    Noticed::Event.where(type: "WorkspaceCapacityApproachingNotifier")
  end

  describe "#perform" do
    it "dispatches WorkspaceCapacityApproachingNotifier when a workspace is at >= 80% of max_members" do
      workspace_at_threshold

      expect {
        described_class.perform_now
      }.to change { capacity_events.count }.by(1)

      event = capacity_events.last
      expect(event.params[:metric]).to eq("members")
      expect(event.params[:current]).to eq(4)
      expect(event.params[:limit]).to eq(5)
    end

    it "delivers in-app notifications to every owner of an over-threshold workspace" do
      workspace = create(:workspace, max_members: 5)
      owners = [ add_owner(workspace), add_owner(workspace) ]
      add_members(workspace, 2)

      described_class.perform_now

      owners.each do |owner|
        expect(
          Noticed::Notification
            .where(recipient: owner, type: "WorkspaceCapacityApproachingNotifier::Notification").count
        ).to eq 1
      end
    end

    it "does NOT dispatch when a workspace is below 80% of max_members" do
      add_owner(create(:workspace, max_members: 10)) # 1 of 10 seats

      expect {
        described_class.perform_now
      }.not_to change { capacity_events.count }
    end

    it "processes multiple workspaces independently" do
      over = workspace_at_threshold
      add_owner(create(:workspace, max_members: 10))

      expect {
        described_class.perform_now
      }.to change { capacity_events.count }.by(1)

      expect(capacity_events.last.record_id).to eq(over.id)
    end

    it "skips discarded workspaces" do
      workspace_at_threshold.discard!

      expect {
        described_class.perform_now
      }.not_to change { capacity_events.count }
    end

    # One of 100 seats, so only its storage can set the warning off.
    def workspace_storing(bytes, of:)
      allow(StoredFiles.config).to receive(:workspace_storage).and_return(of)
      create(:workspace, max_members: 100).tap do |workspace|
        add_owner(workspace)
        create(:stored_file, workspace:).seal_upload!(StringIO.new("kept")).upload.blob.update_columns(byte_size: bytes)
      end
    end

    it "warns at 80% of the storage limit, in sizes a person reads" do
      workspace = workspace_storing(8.gigabytes, of: 10.gigabytes)

      described_class.perform_now

      message = Noticed::Notification.where(type: "WorkspaceCapacityApproachingNotifier::Notification").sole.message
      expect(message).to eq("#{workspace.name} is approaching its storage limit (8 GB of 10 GB)")
    end

    it "does not warn just under 80% of the storage limit" do
      workspace_storing(8.gigabytes - 1, of: 10.gigabytes)

      expect { described_class.perform_now }.not_to change { capacity_events.count }
    end

    it "does not warn about storage when there is no limit" do
      workspace_storing(8.gigabytes, of: nil)

      expect { described_class.perform_now }.not_to change { capacity_events.count }
    end

    it "does not sweep the projects metric in v1 (members-only by design)" do
      # At 100% of max_projects but well under max_members.
      workspace = create(:workspace, max_members: 100, max_projects: 1)
      owner = add_owner(workspace)
      create(:project, workspace: workspace, created_by: owner)

      expect {
        described_class.perform_now
      }.not_to change { capacity_events.count }
    end
  end
end
