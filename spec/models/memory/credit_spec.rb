require "rails_helper"

RSpec.describe Memory::Credit, type: :model do
  it "names a member" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    expect(memory.credit).to have_attributes(name: "Wren Hollis", former_member?: false, anonymous?: false)
  end

  it "reads a community's memberships already loaded, with the same answers, and no query per person" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)

    stayed = create(:membership, workspace: community).user
    gone = create(:membership, workspace: community).user
    community.memberships.find_by!(user: gone).leave!(remove_name: true)
    loaded = Workspace.includes(:memberships).find(community.id)

    queries = []
    counting = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    credits = ActiveSupport::Notifications.subscribed(counting, "sql.active_record") do
      [ described_class.of(stayed, community: loaded), described_class.of(gone, community: loaded) ]
    end

    expect(queries).to be_empty
    expect(credits).to eq([ described_class.of(stayed, community: community), described_class.of(gone, community: community) ])
    expect(credits.last).to have_attributes(name: nil, former_member?: true)
  end

  it "names someone who left, as a former member" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    memory
    author_membership.leave!

    expect(memory.credit).to have_attributes(name: "Wren Hollis", former_member?: true)
  end

  it "credits someone who removed their name as a former member, with no name" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    memory
    author_membership.leave!(remove_name: true)

    expect(memory.credit).to have_attributes(name: nil, former_member?: true, anonymous?: false)
  end

  it "keeps the name of someone an admin removed" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    memory
    author_membership.deactivate!(removed_by: admin)

    expect(memory.credit).to have_attributes(name: "Wren Hollis", former_member?: true)
  end

  it "names them as a member again once they come back" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    memory
    author_membership.leave!(remove_name: true)
    author_membership.reactivate!(granted_by: admin)

    expect(memory.credit).to have_attributes(name: "Wren Hollis", former_member?: false)
  end

  it "keeps an anonymous memory anonymous after its author leaves, with no former-member label" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user

    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    author_membership.leave!

    expect(anonymous.credit).to have_attributes(name: nil, former_member?: false, anonymous?: true)
  end

  it "credits someone with no membership row at all by name, as a former member" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    memory
    author_membership.delete

    expect(memory.credit).to have_attributes(name: "Wren Hollis", former_member?: true)
  end

  it "answers per community: a member here who left elsewhere is still a member here" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
    author = author_membership.user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    elsewhere = create(:workspace)
    create(:membership, workspace: elsewhere, user: author).leave!

    expect(memory.credit.former_member?).to be(false)
  end

  describe "a resource's credit" do
    it "names its contributor, a former member once they leave" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
      author = author_membership.user
      memory = create(:memory, workspace: community, author: author, visibility: "community")
      contributor_membership = create(:membership, workspace: community, user: create(:user, first_name: "Odile", last_name: "Marsh"))
      perspective = create(:memory_resource, memory: memory, contributor: contributor_membership.user)

      perspective
      contributor_membership.leave!

      expect(perspective.credit).to have_attributes(name: "Odile Marsh", former_member?: true)
    end

    it "keeps the author's own resource on an anonymous memory anonymous" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
      author = author_membership.user

      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      expect(anonymous.resources.first.credit.anonymous?).to be(true)
    end

    it "names someone else's perspective on an anonymous memory; the memory's anonymity is its author's" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      author_membership = create(:membership, workspace: community, user: create(:user, first_name: "Wren", last_name: "Hollis"))
      author = author_membership.user
      contributor_membership = create(:membership, workspace: community, user: create(:user, first_name: "Odile", last_name: "Marsh"))

      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      other = create(:memory_resource, memory: anonymous, contributor: contributor_membership.user)

      expect(other.credit.name).to eq("Odile Marsh")
    end
  end
end
