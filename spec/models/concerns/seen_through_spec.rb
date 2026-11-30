require "rails_helper"

RSpec.describe SeenThrough, community_members: true, taking_part: true do
  it "answers only for the viewer it was read for, and only on that object" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    viewer = member_in(community)
    someone_else = member_in(community)

    memory.seen_by!(viewer)

    expect(memory.seen_by?(viewer)).to be(true)
    expect(memory.seen_by?(someone_else)).to be(false)
    expect(memory.seen_by?(nil)).to be(false)
    expect(Memory.find(memory.id).seen_by?(viewer)).to be(false)
  end

  it "asks a question once only for a record a page read, and every time otherwise" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    asked = 0

    2.times { memory.answer_once(:held) { asked += 1 } }
    expect(asked).to eq(2)

    memory.seen_by!(member_in(community))
    2.times { memory.answer_once(:held) { asked += 1 } }
    expect(asked).to eq(3)
  end

  it "never lets a policy for one viewer pass on another viewer's reading" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author, visibility: "only_me")
    Current.workspace = community
    outsider = member_in(community)

    memory.seen_by!(author)

    expect(PersonalHidePolicy.new(outsider, PersonalHide.new(user: outsider, memory: memory)).create?).to be(false)
    expect(FlagPolicy.new(outsider, Flag.new(flaggable: memory, flagger: outsider)).create?).to be(false)
  ensure
    Current.workspace = nil
  end
end
