require "rails_helper"

# Where a block holds, as Settings widens it to every community the two share and narrows it back.
# /docs/developer/blocks
RSpec.describe "Where a block holds", type: :request, community_members: true, taking_part: true do
  def blocked_in?(workspace, ben:)
    get workspace_person_path(workspace, membership_of(ben, workspace))
    parsed_page.at_css("form[action='#{workspace_person_block_path(workspace, membership_of(ben, workspace))}']").present?
  end

  def asked_in?(workspace)
    get workspace_path(workspace)
    parsed_page.at_css("[data-block-prompt]").present?
  end

  it "holds in the other community once widened, which stops asking; narrowed back, it holds only where it was made" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    block = Block.create!(workspace: community, blocker: ana, blocked: ben)
    sign_in(ana)
    expect([ blocked_in?(choir, ben:), asked_in?(choir) ]).to eq([ false, true ])

    patch settings_block_path(block), params: { block: { everywhere: "1" } }
    expect([ blocked_in?(choir, ben:), asked_in?(choir), blocked_in?(community, ben:) ]).to eq([ true, false, true ])
    expect(Memory.visible_to(ben).where(id: community_memory(choir, ana, body: "Choir practice.").id)).to be_empty

    patch settings_block_path(block), params: { block: { everywhere: "0" } }
    expect([ blocked_in?(choir, ben:), asked_in?(choir), blocked_in?(community, ben:) ]).to eq([ false, true, true ])
  end

  it "widens a block made in a community the blocker has since left" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    block = Block.create!(workspace: choir, blocker: ana, blocked: ben)
    membership_of(ana, choir).leave!
    sign_in(ana)

    patch settings_block_path(block), params: { block: { everywhere: "1" } }

    expect(block.reload.everywhere).to be(true)
    expect(blocked_in?(community, ben:)).to be(true)
  end

  it "blocks everywhere from here when a block already holds elsewhere, keeping both, and asks nowhere" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(ana, ben)

    Block.create!(workspace: choir, blocker: ana, blocked: ben)
    sign_in(ana)

    post workspace_person_block_path(community, membership_of(ben, community)), params: { block: { everywhere: "1" } }

    expect(Block.where(blocker: ana, blocked: ben).pluck(:workspace_id, :everywhere)).to contain_exactly([ choir.id, false ], [ community.id, true ])
    expect([ asked_in?(community), asked_in?(choir), blocked_in?(choir, ben:) ]).to eq([ false, false, true ])
  end
end
