require "rails_helper"

RSpec.describe MemoryLinkPolicy, :community_members, taking_part: true do
  after { Current.workspace = nil }

  it "lets the upstream author alone take a link off, while the community takes changes" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    upstream_author = member_in(community)
    writer = member_in(community)
    upstream = community_memory(community, upstream_author)
    following_memory(community, by: writer, to: upstream)
    link = MemoryLink.active.sole

    expect(described_class.new(upstream_author, link).destroy?).to be(true)
    expect(described_class.new(writer, link).destroy?).to be(false)
    expect(described_class.new(member_in(community, :admin), link).destroy?).to be(false)

    community.update!(archived_at: Time.current)
    expect(described_class.new(upstream_author, link.reload).destroy?).to be(false)
  end

  it "refuses a link already taken off, and anyone outside the community" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    upstream_author = member_in(community)
    writer = member_in(community)
    upstream = community_memory(community, upstream_author)
    following_memory(community, by: writer, to: upstream)
    link = MemoryLink.active.sole

    link.remove!(by: upstream_author)
    expect(described_class.new(upstream_author, link).destroy?).to be(false)

    Current.workspace = create(:membership, workspace: create(:workspace), user: upstream_author).workspace
    expect(described_class.new(upstream_author, link).destroy?).to be(false)
  end
end
