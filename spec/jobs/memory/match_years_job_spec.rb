require "rails_helper"

RSpec.describe Memory::MatchYearsJob, community_members: true, taking_part: true do
  it "fills in a missing year, corrects a wrong one and clears one left without a date, touching nothing else" do
    community = lakeside
    author = member_in(community)
    missing, wrong, right = Array.new(3) { carnival(community, author) }
    left_over, undated = Array.new(2) { community_memory(community, author) }
    missing.update_columns(happened_year: nil)
    wrong.update_columns(happened_year: 1951)
    left_over.update_columns(happened_year: 1952)
    memories = [ missing, wrong, right, left_over, undated ]
    before = memories.map { it.reload.updated_at }

    described_class.perform_now

    expect(memories.map { it.reload.happened_year }).to eq([ 1987, 1987, 1987, nil, nil ])
    expect(memories.map(&:updated_at)).to eq(before)
  end
end
