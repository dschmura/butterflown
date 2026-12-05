require "rails_helper"

# Someone blocked in one community, met again in another: the blocker is asked once, privately, on the community's
# home, whether to block them here too. /docs/developer/blocks
RSpec.describe "Asked about someone blocked elsewhere", type: :request, community_members: true, taking_part: true do
  def prompts = parsed_page.css("[data-block-prompt]")

  def answer(answer, person:, community:) = post(workspace_block_prompts_path(community), params: { person_id: membership_of(person, community).id, answer: answer })

  it "asks the blocker on the community's home, naming the person in its heading and where they blocked them" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    sign_in(viewer)

    get workspace_path(community)

    expect(prompts.size).to eq(1)
    expect(prompts.first.at_css("h2").text.squish).to eq(I18n.t("workspaces.memories.block_prompts.heading", name: "Ben Okafor"))
    expect(prompts.first.text.squish).to include(I18n.t("workspaces.memories.block_prompts.body", community: "Northside Choir"))
    expect(prompts.first.css("button").map { |button| button.text.squish })
      .to eq([ I18n.t("workspaces.memories.block_prompts.block", name: "Ben Okafor"), I18n.t("workspaces.memories.block_prompts.keep") ])
  end

  it "never asks the person blocked, anyone else, or a guest, who has no people pages to block from here" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    guest = person_in(community, "Dev", "Patel", :viewer)
    create(:membership, workspace: choir, user: guest)
    Block.create!(workspace: choir, blocker: guest, blocked: ben)

    [ ben, person_in(community, "Cleo", "Marsh"), guest ].each do |person|
      sign_in(person)
      get workspace_path(community)
      expect(prompts).to be_empty
    end
  end

  it "asks each of two people who blocked each other, and one answer leaves the other's question and block alone" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    Block.create!(workspace: choir, blocker: ben, blocked: viewer)
    sign_in(ben)
    get workspace_path(community)
    expect(prompts.size).to eq(1)

    answer("block", person: viewer, community:)
    sign_in(viewer)
    get workspace_path(community)

    expect(prompts.size).to eq(1)
    expect(Block.where(workspace: community).pluck(:blocker_id)).to eq([ ben.id ])
  end

  it "blocks them here on a yes, and asks no more" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    sign_in(viewer)

    answer("block", person: ben, community:)

    expect(Block.where(workspace: community, blocker: viewer, blocked: ben)).to exist
    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:notice]).to eq(I18n.t("workspaces.block_prompts.create.blocked", name: "Ben Okafor"))
    get workspace_path(community)
    expect(prompts).to be_empty
  end

  it "blocks nothing on a no, and asks no more, even after the first block is widened and narrowed back" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    choir_block = Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    sign_in(viewer)

    answer("keep", person: ben, community:)
    expect(Block.where(workspace: community)).to be_empty
    expect(flash[:notice]).to eq(I18n.t("workspaces.block_prompts.create.kept", name: "Ben Okafor"))

    patch settings_block_path(choir_block), params: { block: { everywhere: "1" } }
    patch settings_block_path(choir_block), params: { block: { everywhere: "0" } }
    get workspace_path(community)
    expect(prompts).to be_empty
  end

  it "keeps one answer and one block when the button is pressed twice" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    sign_in(viewer)

    2.times { answer("block", person: ben, community:) }

    expect([ BlockPrompt.count, Block.where(workspace: community).count ]).to eq([ 1, 1 ])
  end

  it "answers a second press that lands with the first the same way" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    sign_in(viewer)
    allow(BlockPrompt).to receive(:answer!).and_raise(ActiveRecord::RecordInvalid.new(BlockPrompt.new))

    answer("keep", person: ben, community:)

    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:notice]).to eq(I18n.t("workspaces.block_prompts.create.kept", name: "Ben Okafor"))
  end

  it "asks again in a third community they share, however the second was answered" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    third = community_with(viewer, ben, name: "Eastbrook Rowing")
    sign_in(viewer)
    answer("keep", person: ben, community:)

    get workspace_path(third)

    expect(prompts.size).to eq(1)
  end

  it "answers someone not asked about, and an unknown person, alike: not found, nothing saved" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    cleo = person_in(community, "Cleo", "Marsh")
    sign_in(viewer)

    answers = [ membership_of(cleo, community).id, 999_999 ].map do |id|
      answer_of { post workspace_block_prompts_path(community), params: { person_id: id, answer: "block" } }
    end

    expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
    expect(BlockPrompt.count + Block.where(workspace: community).count).to eq(0)
  end

  it "asks the database the same number of questions with one person to ask about as with several" do
    community = lakeside
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    choir = community_with(viewer, ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)

    sign_in(viewer)
    one = selects_for(workspace_path(community))
    2.times do |i|
      other = person_in(community, "Sam", "Ito #{i}")
      create(:membership, workspace: choir, user: other)
      Block.create!(workspace: choir, blocker: viewer, blocked: other)
    end

    expect(selects_for(workspace_path(community))).to eq(one)
  end
end
