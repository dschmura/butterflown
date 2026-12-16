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

    it "does not show a logo file to a member once the workspace is deleted" do
      workspace = create(:workspace)
      member = add_member(workspace).user
      stored_file = create(:stored_file, holder: workspace, workspace: workspace)

      workspace.discard!

      expect(workspace.stored_file_visible_to?(member, stored_file)).to be(false)
    end

    it "does not show a logo file to a member while the workspace is suspended" do
      workspace = create(:workspace)
      member = add_member(workspace).user
      stored_file = create(:stored_file, holder: workspace, workspace: workspace)

      workspace.suspend!

      expect(workspace.stored_file_visible_to?(member, stored_file)).to be(false)
    end

    it "still shows a logo file to a member of an archived workspace, whose pages still open" do
      workspace = create(:workspace)
      member = add_member(workspace).user
      stored_file = create(:stored_file, holder: workspace, workspace: workspace)

      workspace.archive!

      expect(workspace.stored_file_visible_to?(member, stored_file)).to be(true)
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

    it "does not show a project logo to a workspace member once the project is deleted" do
      project = create(:project)
      member = add_member(project.workspace).user
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      project.discard!

      expect(project.stored_file_visible_to?(member, stored_file)).to be(false)
    end

    it "does not show a project logo to a workspace member once the workspace alone is deleted" do
      project = create(:project)
      member = add_member(project.workspace).user
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      project.workspace.update!(discarded_at: Time.current)

      expect(project.reload.kept?).to be(true)
      expect(project.stored_file_visible_to?(member, stored_file)).to be(false)
    end

    it "does not show a project logo to a workspace member while the workspace is suspended" do
      project = create(:project)
      member = add_member(project.workspace).user
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      project.workspace.suspend!

      expect(project.stored_file_visible_to?(member, stored_file)).to be(false)
    end

    it "does not show a project logo to a workspace member whose membership was removed" do
      project = create(:project)
      membership = add_member(project.workspace)
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      membership.update!(discarded_at: Time.current)

      expect(project.stored_file_visible_to?(membership.user, stored_file)).to be(false)
    end

    it "still shows a project logo to a workspace member when the project is archived, as the project list still draws it" do
      project = create(:project)
      member = add_member(project.workspace).user
      stored_file = create(:stored_file, holder: project, workspace: project.workspace)

      project.archive!

      expect(project.stored_file_visible_to?(member, stored_file)).to be(true)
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

    it "does not show a figure to a project member once the document is deleted" do
      resource = create(:resource, status: "published")
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.discard!

      expect(resource.resourceable.stored_file_visible_to?(resource.project.created_by, figure)).to be(false)
    end

    it "does not show a figure to a project member once the project is deleted" do
      resource = create(:resource, status: "published")
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.project.discard!

      expect(resource.resourceable.stored_file_visible_to?(resource.project.created_by, figure)).to be(false)
    end

    it "does not show a figure to a project member once the workspace alone is deleted" do
      resource = create(:resource, status: "published")
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.project.workspace.update!(discarded_at: Time.current)

      expect(resource.resourceable.stored_file_visible_to?(resource.project.created_by, figure)).to be(false)
    end

    it "does not show a figure to a project member while the workspace is suspended" do
      resource = create(:resource, status: "published")
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.project.workspace.suspend!

      expect(resource.resourceable.stored_file_visible_to?(resource.project.created_by, figure)).to be(false)
    end

    it "does not show a figure to a project member whose workspace membership alone was removed" do
      resource = create(:resource, status: "published")
      member = create(:project_membership, project: resource.project).user
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.project.workspace.memberships.find_by!(user: member).update!(discarded_at: Time.current)

      expect(resource.project.project_memberships.exists?(user: member)).to be(true)
      expect(resource.resourceable.stored_file_visible_to?(member, figure)).to be(false)
    end

    it "still shows a figure to a project member when the project and its workspace are archived, as the document page still opens" do
      resource = create(:resource, status: "published")
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.project.archive!
      resource.project.workspace.archive!

      expect(resource.resourceable.stored_file_visible_to?(resource.project.created_by, figure)).to be(true)
    end

    it "does not show a figure to a project member once the project's docs tool is off" do
      resource = create(:resource, status: "published")
      figure = create(:stored_file, holder: resource.resourceable, workspace: resource.project.workspace)

      resource.project.update!(enabled_tools: resource.project.enabled_tools - [ "docs" ])

      expect(resource.resourceable.stored_file_visible_to?(resource.project.created_by, figure)).to be(false)
    end

    it "keeps a client-visible figure for a client while the docs tool is off, as the client's document page still opens" do
      project = create(:project, clientside_enabled: true)
      document = create(:resource, project: project, status: "published", shared_with_client: true).resourceable
      client = create(:client_access, project: project).user
      figure = create(:stored_file, holder: document, workspace: project.workspace)

      project.update!(enabled_tools: project.enabled_tools - [ "docs" ])

      expect(project.reached_by_client?(client)).to be(true)
      expect(document.stored_file_visible_to?(client, figure)).to be(true)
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

  it "gives a file the app's limits under a holder that keeps the default, whatever its workspace lowered" do
    workspace = create(:workspace, file_limits: { "image" => { "size" => 1_000 } })
    stored_file = create(:stored_file, holder: workspace, workspace:)

    expect([ workspace.workspace_file_limits_apply?, stored_file.limit_for(:size) ]).to eq([ false, StoredFiles.config.image[:size] ])
  end

  it "gives a file its workspace's limits under a holder that says they apply" do
    workspace = create(:workspace, file_limits: { "image" => { "size" => 1_000 } })
    workspace.define_singleton_method(:workspace_file_limits_apply?) { true }
    stored_file = create(:stored_file, holder: workspace, workspace:)

    expect(stored_file.limit_for(:size)).to eq(1_000)
  end

  it "says the workspace's limits apply to a holder that writes rich text" do
    expect(create(:document).workspace_file_limits_apply?).to be(true)
  end

  it "says they apply to a rich-text writer that includes HoldsFiles after WritesRichTextFiles" do
    holder = Class.new(ApplicationRecord) do
      self.table_name = "documents"
      include WritesRichTextFiles
      include HoldsFiles
    end

    expect(holder.new.workspace_file_limits_apply?).to be(true)
  end

  it "lets nobody copy a file into other writing by default, its uploader included" do
    uploader = create(:user)
    holders = [ uploader, create(:workspace), create(:project) ]

    answers = holders.map { |holder| holder.stored_file_copyable_by?(uploader, create(:stored_file, holder:, uploader:)) }

    expect(answers).to all(be(false))
  end

  it "lets a file in a document's own text be copied, whoever uploaded it" do
    document = create(:document)
    figure = create(:stored_file, holder: document, uploader: create(:user))

    expect(document.stored_file_copyable_by?(create(:user), figure)).to be(true)
  end

  it "crops the public copy of a user's avatar and a workspace's logo, and of nothing else by default" do
    holders = [ create(:user), create(:workspace), create(:document) ]

    cropped = holders.map { |holder| holder.stored_file_cropped?(create(:stored_file)) }

    expect(cropped).to eq([ true, true, false ])
  end
end
