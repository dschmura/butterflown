require "rails_helper"

# What happens to blocks, block reports and the elsewhere prompt's answers when the people or the community they
# belong to go. /docs/developer/blocks
RSpec.describe "Blocks when people and communities go", type: :model, community_members: true do
  def rows = [ Block.count, BlockReport.count, BlockPrompt.count ]

  def block_both_ways_with_a_prompt(ben:, community:, ana:, choir:)
    Block.create!(workspace: choir, blocker: ana, blocked: ben)
    Block.create!(workspace: community, blocker: ben, blocked: ana)
    BlockPrompt.answer!(user: ana, workspace: community, blocked: ben, block: false)
  end

  it "takes a destroyed person's blocks and prompt answers with them, whichever side they were on" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    block_both_ways_with_a_prompt(ben:, community:, ana:, choir:)

    ben.destroy!

    expect(rows).to eq([ 0, 0, 0 ])
  end

  it "takes a prompt answer with the person it was about, and with the one asked" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    BlockPrompt.create!(workspace: community, user: ana, blocked: ben)
    BlockPrompt.create!(workspace: community, user: ben, blocked: ana)

    ana.destroy!

    expect(BlockPrompt.count).to eq(0)
  end

  it "takes a destroyed community's blocks, reports and prompt answers with it, and leaves the other community's" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    block_both_ways_with_a_prompt(ben:, community:, ana:, choir:)
    BlockReport.create!(workspace: community, reporter: ben, reported: ana, reason: "other")

    community.destroy!

    expect(rows).to eq([ 1, 0, 0 ])
    expect(Block.sole.workspace).to eq(choir)
  end

  it "keeps every row when an account is deleted, since the account stays as a tombstone" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    block_both_ways_with_a_prompt(ben:, community:, ana:, choir:)
    BlockReport.create!(workspace: community, reporter: ben, reported: ana, reason: "other")
    ben.request_deletion!
    travel 31.days

    ben.complete_deletion!

    expect(ben.reload).to be_deleted
    expect(rows).to eq([ 2, 1, 1 ])
  end

  it "drops a deleted account's own prompt answers, and keeps its blocks both ways and the report about it" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    block_both_ways_with_a_prompt(ben:, community:, ana:, choir:)
    BlockReport.create!(workspace: community, reporter: ben, reported: ana, reason: "other")
    ana.request_deletion!
    travel 31.days

    ana.complete_deletion!

    expect(ana.reload).to be_deleted
    expect(rows).to eq([ 2, 1, 0 ])
  end

  it "refuses to destroy someone a block report names, so the admins' record can't vanish with a row" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    Block.create!(workspace: community, blocker: ben, blocked: ana)
    BlockReport.create!(workspace: community, reporter: ben, reported: ana, reason: "other")

    expect { ana.destroy }.to raise_error(ActiveRecord::InvalidForeignKey)
    expect { ben.destroy }.to raise_error(ActiveRecord::InvalidForeignKey)
    expect(BlockReport.count).to eq(1)
  end
end
