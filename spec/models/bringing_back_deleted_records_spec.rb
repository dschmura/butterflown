require "rails_helper"

RSpec.describe "Bringing back a deleted record", type: :model do
  it "brings back a workspace with the projects deleted along with it, and not one deleted before" do
    workspace = create(:workspace)
    together = Array.new(2) { create(:project, workspace:) }
    earlier = create(:project, workspace:)
    travel_to(1.day.ago) { earlier.discard! }
    workspace.discard!

    Workspace.find(workspace.id).undiscard!

    expect(workspace.reload).to be_kept
    expect(workspace.projects.kept).to match_array(together)
  end

  it "refuses a project whose workspace is still deleted, since it would go with it" do
    project = create(:project)
    project.workspace.discard!

    expect { Project.find(project.id).undiscard! }.to raise_error(Discardable::ParentDiscarded, /workspace/)
    expect(project.reload).to be_discarded
  end

  it "refuses a document whose project is still deleted, since it would go with it" do
    resource = create(:resource)
    resource.discard!
    resource.project.discard!

    expect { Resource.find(resource.id).undiscard! }.to raise_error(Discardable::ParentDiscarded, /project/)
    expect(resource.reload).to be_discarded
  end

  it "brings back a document or project whose parent is not deleted" do
    resource = create(:resource).tap(&:discard!)
    project = create(:project).tap(&:discard!)

    [ resource, project ].each(&:undiscard!)

    expect([ resource, project ].map(&:reload)).to all(be_kept)
  end
end
