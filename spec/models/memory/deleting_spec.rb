require "rails_helper"

RSpec.describe Memory, "#discard!", type: :model, community_members: true do
  def memory_in(community) = create(:memory, workspace: community, author: member_in(community), visibility: "community")

  it "keeps the first deletion's date when deleted again, so the 90 days never restart" do
    memory = memory_in(lakeside)
    first = Time.zone.local(2026, 11, 1, 9)

    travel_to(first) { memory.discard! }
    travel_to(first + 3.days) { memory.discard! }

    expect(memory.reload.discarded_at).to eq(first)
  end

  it "keeps the first date when two deletes race, each holding the memory as it was before" do
    memory = memory_in(lakeside)
    one = Memory.find(memory.id)
    other = Memory.find(memory.id)
    first = Time.zone.local(2026, 11, 1, 9)

    travel_to(first) { one.discard! }
    travel_to(first + 1.minute) { other.discard! }

    expect([ memory.reload.discarded_at, other.discarded_at ]).to eq([ first, first ])
  end
end
