require "rails_helper"

RSpec.describe Workspace, "#destroy!" do
  # Found again, so no association loaded by the arranging hides a missing rule.
  def destroy_afresh(workspace) = Workspace.find(workspace.id).destroy!

  it "takes an upload nobody saved with it, and leaves another workspace's alone" do
    workspace = create(:workspace)
    create(:stored_file, workspace:)
    others = create(:stored_file, workspace: create(:workspace))

    destroy_afresh(workspace)

    expect(StoredFile.all).to contain_exactly(others)
  end

  it "takes a video link nobody saved with it" do
    workspace = create(:workspace)
    create(:embed, workspace:)

    destroy_afresh(workspace)

    expect(Embed.where(workspace_id: workspace.id)).to be_empty
  end

  it "takes a video's poster and captions with the video" do
    workspace = create(:workspace)
    video = create(:stored_file, workspace:, kind: "video")
    create(:stored_file, workspace:, parent: video, slot: "poster")

    destroy_afresh(workspace)

    expect(StoredFile.where(workspace_id: workspace.id)).to be_empty
  end

  it "takes invitations to its own roles with it, a project's included" do
    workspace = create(:workspace)
    role = create(:role, workspace:)
    create(:invitation, invitable: workspace, role:)
    create(:invitation, invitable: create(:project, workspace:), role:)

    destroy_afresh(workspace)

    expect(Invitation.where(role_id: role.id)).to be_empty
    expect(Role.where(id: role.id)).to be_empty
  end

  it "takes a member who holds one of its own roles with it" do
    workspace = create(:workspace)
    role = create(:role, workspace:)
    create(:membership, workspace:, role:)

    destroy_afresh(workspace)

    expect(Membership.where(workspace_id: workspace.id)).to be_empty
  end
end
