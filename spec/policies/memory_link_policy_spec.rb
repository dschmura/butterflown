require "rails_helper"

RSpec.describe MemoryLinkPolicy, :community_members, taking_part: true do
  let(:community) { create(:workspace, max_members: 30).tap { |w| Current.workspace = w } }
  let(:upstream_author) { community_member }
  let(:writer) { community_member }
  let(:upstream) { community_memory(community, upstream_author) }
  let(:link) do
    community_memory(community, writer).tap { |memory| memory.follows_memory_id = upstream.id and memory.save! }
    MemoryLink.active.sole
  end

  after { Current.workspace = nil }

  it "lets the upstream author alone take a link off, while the community takes changes" do
    expect(described_class.new(upstream_author, link).destroy?).to be(true)
    expect(described_class.new(writer, link).destroy?).to be(false)
    expect(described_class.new(community_member(:admin), link).destroy?).to be(false)

    community.update!(archived_at: Time.current)
    expect(described_class.new(upstream_author, link.reload).destroy?).to be(false)
  end

  it "refuses a link already taken off, and anyone outside the community" do
    link.remove!(by: upstream_author)
    expect(described_class.new(upstream_author, link).destroy?).to be(false)

    Current.workspace = create(:membership, workspace: create(:workspace), user: upstream_author).workspace
    expect(described_class.new(upstream_author, link).destroy?).to be(false)
  end
end
