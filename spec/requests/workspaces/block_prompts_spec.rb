require "rails_helper"

# Someone blocked in one community, met again in another: the blocker is asked once, privately, on the community's
# home, whether to block them here too. /docs/developer/blocks
RSpec.describe "Asked about someone blocked elsewhere", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:choir) { create(:workspace, name: "Northside Choir") }
  let(:viewer) { person_in(community, "Ana", "Ruiz") }
  let(:ben) { person_in(community, "Ben", "Okafor") }

  before do
    [ viewer, ben ].each { |person| create(:membership, workspace: choir, user: person) }
    Block.create!(workspace: choir, blocker: viewer, blocked: ben)
  end

  def prompt = parsed_page.at_css("[data-block-prompt]")

  it "asks the blocker on the community's home, naming the person and where they blocked them" do
    sign_in(viewer)

    get workspace_path(community)

    expect(prompt.text.squish).to include(I18n.t("workspaces.memories.block_prompts.body", name: "Ben Okafor", community: "Northside Choir"))
    expect(prompt.css("button").map { |button| button.text.squish })
      .to eq([ I18n.t("workspaces.memories.block_prompts.block", name: "Ben Okafor"), I18n.t("workspaces.memories.block_prompts.keep") ])
  end

  it "never asks the person blocked, or anyone else" do
    [ ben, person_in(community, "Cleo", "Marsh") ].each do |person|
      sign_in(person)
      get workspace_path(community)
      expect(prompt).to be_nil
    end
  end

  it "never asks a guest, who has no people pages to block from here" do
    guest = person_in(community, "Dev", "Patel", :viewer)
    create(:membership, workspace: choir, user: guest)
    Block.create!(workspace: choir, blocker: guest, blocked: ben)
    sign_in(guest)

    get workspace_path(community)

    expect(prompt).to be_nil
  end

  it "blocks them here on a yes, and asks no more" do
    sign_in(viewer)

    post workspace_block_prompts_path(community), params: { person_id: membership_of(ben, community).id, answer: "block" }

    expect(Block.where(workspace: community, blocker: viewer, blocked: ben)).to exist
    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:notice]).to eq(I18n.t("workspaces.block_prompts.create.blocked", name: "Ben Okafor"))
    get workspace_path(community)
    expect(prompt).to be_nil
  end

  it "blocks nothing on a no, and asks no more" do
    sign_in(viewer)

    post workspace_block_prompts_path(community), params: { person_id: membership_of(ben, community).id, answer: "keep" }

    expect(Block.where(workspace: community)).to be_empty
    expect(flash[:notice]).to eq(I18n.t("workspaces.block_prompts.create.kept", name: "Ben Okafor"))
    get workspace_path(community)
    expect(prompt).to be_nil
  end

  it "answers someone not asked about, and an unknown person, alike: not found, nothing saved" do
    cleo = person_in(community, "Cleo", "Marsh")
    sign_in(viewer)

    answers = [ membership_of(cleo, community).id, 999_999 ].map do |id|
      post workspace_block_prompts_path(community), params: { person_id: id, answer: "block" }
      [ response.status, response.location ]
    end

    expect(answers.uniq).to eq([ [ 302, root_url ] ])
    expect(BlockPrompt.count + Block.where(workspace: community).count).to eq(0)
  end

  it "asks the database the same number of questions with one person to ask about as with several" do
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
