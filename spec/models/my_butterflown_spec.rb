require "rails_helper"

RSpec.describe MyButterflown, type: :model, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:author) { member_in(community) }
  let(:admin) { member_in(community, :admin) }

  def lists(person)
    mine = described_class.new(person)
    # Each request read as the page reads it, with its community's name.
    (mine.asked_of_you + mine.your_requests).each { |request| request.workspace.name }
    (mine.hidden_memories + mine.hidden_parts).each(&:credit)
    [ mine.asked_of_you, mine.your_requests, mine.reflections_to_keep, mine.hidden_memories, mine.hidden_parts ]
  end

  it "lists only what belongs to communities they are still a member of" do
    asker = member_in(community)
    memory = community_memory(community, author)
    reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")
    RemovalRequest.create!(memory_resource: memory.own_parts.first, requester: asker, recipients: "author", reason: "Please.")
    memory.hide_for!(asker)
    reflection.hide_for!(asker)
    expect(lists(asker).map(&:size)).to eq([ 0, 1, 0, 1, 2 ])
    expect(lists(author).first.size).to eq(1)

    community.memberships.find_by!(user: asker).leave!
    community.memberships.find_by!(user: author).remove_for_cause!(by: admin, reason: "Harassment.")

    expect(lists(asker).map(&:size)).to all(eq(0))
    expect(lists(author).map(&:size)).to all(eq(0))
  end
end
