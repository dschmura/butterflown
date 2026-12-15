require "rails_helper"

RSpec.describe HoldsFiles do
  describe "User" do
    it "shows an avatar original to its user alone" do
      user = create(:user)
      stored_file = create(:stored_file, holder: user, uploader: user)
      workspace = create(:workspace)
      neighbour = add_member(workspace).user
      add_member(workspace, user: user)

      expect(user.stored_file_visible_to?(user, stored_file)).to be(true)
      expect(user.stored_file_visible_to?(neighbour, stored_file)).to be(false)
      expect(user.stored_file_original_for?(user, stored_file)).to be(true)
      expect(user.stored_file_original_for?(neighbour, stored_file)).to be(false)
    end

    it "keeps an avatar original for its user even when someone else uploaded it" do
      user = create(:user)
      stored_file = create(:stored_file, holder: user, uploader: create(:user))

      expect(user.stored_file_original_for?(user, stored_file)).to be(true)
      expect(user.stored_file_original_for?(stored_file.uploader, stored_file)).to be(false)
    end
  end

  describe "Workspace" do
    it "shows a logo file to that workspace's members, not to a member of another workspace while Current.workspace is theirs" do
      workspace = create(:workspace)
      other_workspace = create(:workspace)
      member = add_member(workspace).user
      outsider = add_member(other_workspace).user
      stored_file = create(:stored_file, holder: workspace, workspace: workspace)
      Current.workspace = other_workspace

      expect(workspace.stored_file_visible_to?(member, stored_file)).to be(true)
      expect(workspace.stored_file_visible_to?(outsider, stored_file)).to be(false)
    ensure
      Current.reset
    end

    it "does not show a logo file to a removed member" do
      workspace = create(:workspace)
      membership = add_member(workspace)
      membership.update!(discarded_at: Time.current)
      stored_file = create(:stored_file, holder: workspace, workspace: workspace)

      expect(workspace.stored_file_visible_to?(membership.user, stored_file)).to be(false)
    end

    it "gives the logo original to its uploader alone" do
      workspace = create(:workspace)
      uploader = add_member(workspace).user
      colleague = add_member(workspace).user
      stored_file = create(:stored_file, holder: workspace, workspace: workspace, uploader: uploader)

      expect(workspace.stored_file_original_for?(uploader, stored_file)).to be(true)
      expect(workspace.stored_file_original_for?(colleague, stored_file)).to be(false)
    end
  end

  describe "Project" do
    it "shows a project logo to the project's workspace members and to a client whose access reaches the project" do
      project = create(:project, clientside_enabled: true)
      member = add_member(project.workspace).user
      client = create(:client_access, project: project).user
      stranger = create(:user)
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      expect(project.stored_file_visible_to?(member, stored_file)).to be(true)
      expect(project.stored_file_visible_to?(client, stored_file)).to be(true)
      expect(project.stored_file_visible_to?(stranger, stored_file)).to be(false)
    end

    it "refuses a client whose access was discarded" do
      project = create(:project, clientside_enabled: true)
      access = create(:client_access, project: project)
      access.discard!
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      expect(project.stored_file_visible_to?(access.user, stored_file)).to be(false)
    end

    it "refuses a client once the project's client area is off" do
      project = create(:project, clientside_enabled: true)
      client = create(:client_access, project: project).user
      project.update_column(:clientside_enabled, false)
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      expect(project.stored_file_visible_to?(client, stored_file)).to be(false)
    end
  end

  describe "Document" do
    it "shows a figure to a project member and to a client with access to a client-visible resource, and not to a workspace member outside the project" do
      project = create(:project, clientside_enabled: true)
      document = create(:resource, project: project, status: "published", shared_with_client: true).resourceable
      hidden = create(:resource, project: project, status: "published", shared_with_client: false).resourceable
      project_member = project.created_by
      workspace_member = add_member(project.workspace).user
      client = create(:client_access, project: project).user
      figure = create(:stored_file, holder: document, workspace: project.workspace)
      hidden_figure = create(:stored_file, holder: hidden, workspace: project.workspace)

      expect(document.stored_file_visible_to?(project_member, figure)).to be(true)
      expect(document.stored_file_visible_to?(client, figure)).to be(true)
      expect(document.stored_file_visible_to?(workspace_member, figure)).to be(false)
      expect(hidden.stored_file_visible_to?(client, hidden_figure)).to be(false)
    end

    it "refuses a client whose access was discarded" do
      project = create(:project, clientside_enabled: true)
      document = create(:resource, project: project, status: "published", shared_with_client: true).resourceable
      access = create(:client_access, project: project)
      access.discard!
      figure = create(:stored_file, holder: document, workspace: project.workspace)

      expect(document.stored_file_visible_to?(access.user, figure)).to be(false)
    end

    it "shows nothing to anyone when the document has no resource" do
      document = create(:document)
      stored_file = create(:stored_file, holder: document)

      expect(document.stored_file_visible_to?(create(:user), stored_file)).to be(false)
    end
  end

  it "destroys stored files with their holder" do
    project = create(:project)
    create(:stored_file, holder: project, workspace: project.workspace)

    expect { project.destroy! }.to change(StoredFile, :count).by(-1)
  end

  it "defaults to no limits of its own" do
    expect(create(:workspace).stored_file_limits).to eq({})
  end

  it "crops the public copy of a user's avatar and a workspace's logo, and of nothing else by default" do
    holders = [ create(:user), create(:workspace), create(:document) ]

    cropped = holders.map { |holder| holder.stored_file_cropped?(create(:stored_file)) }

    expect(cropped).to eq([ true, true, false ])
  end
end
