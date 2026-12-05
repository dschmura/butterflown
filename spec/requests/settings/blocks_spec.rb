require "rails_helper"

# The people you blocked, in every community, kept in Settings: widen a block to every community you share, narrow it
# back, or lift it. Nobody is told either way. /docs/developer/blocks
RSpec.describe "Blocked people in Settings", type: :request, community_members: true, taking_part: true do
  def rows = parsed_page.css("[data-block]").map { |row| row.css("[data-block-name], [data-block-where]").map { |cell| cell.text.squish } }

  it "lists only the viewer's blocks, by name and where each holds, never anyone's block of them" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(choir, "Cleo", "Marsh")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    Block.create!(workspace: choir, blocker: viewer, blocked: cleo, everywhere: true)
    Block.create!(workspace: community, blocker: ben, blocked: viewer)
    sign_in(viewer)

    get settings_blocks_path

    expect(response).to have_http_status(:ok)
    expect(rows).to eq([
      [ "Ben Okafor", I18n.t("settings.blocks.index.in_community", community: "Lakeside School") ],
      [ "Cleo Marsh", I18n.t("settings.blocks.index.everywhere") ]
    ])
  end

  it "keeps a block made in a community the viewer has left, so it can still be lifted" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    membership_of(viewer, community).leave!
    sign_in(viewer)

    get settings_blocks_path
    expect(rows.map(&:first)).to eq([ "Ben Okafor" ])

    delete settings_block_path(Block.sole)
    expect(Block.count).to eq(0)
  end

  it "keeps a block on an account deleted with its name off, listed as a former member, so it can still be lifted" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    ben.request_deletion!(remove_name: true)
    ben.complete_deletion!(now: 31.days.from_now)
    sign_in(viewer)

    get settings_blocks_path
    expect(rows.map(&:first)).to eq([ I18n.t("memories.credit.former_member") ])

    delete settings_block_path(Block.sole)
    expect(flash[:notice]).to eq(I18n.t("settings.blocks.destroy.unblocked", name: I18n.t("memories.credit.former_member")))
    expect(Block.count).to eq(0)
  end

  it "keeps a deleted account that kept its name listed by that name" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    ben.request_deletion!
    ben.complete_deletion!(now: 31.days.from_now)
    sign_in(viewer)

    get settings_blocks_path

    expect(rows.map(&:first)).to eq([ "Ben Okafor" ])
  end

  it "says so when there's nobody blocked, and where blocking starts" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    create(:membership, workspace: choir, user: viewer)

    sign_in(viewer)

    get settings_blocks_path

    text = parsed_page.text.squish
    expect(text).to include(I18n.t("settings.blocks.index.none"))
    expect(text).to include(I18n.t("settings.blocks.index.none_description"))
  end

  it "lists them under a heading, with buttons that start with what they show" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    get settings_blocks_path

    list = parsed_page.at_css("section[aria-labelledby='blocked-people-heading']")
    expect(list.at_css("h2#blocked-people-heading").text.squish).to eq(I18n.t("settings.blocks.index.list_heading"))
    list.css("button").each { |button| expect(button["aria-label"]).to start_with(button.text.squish) }
  end

  it "shows each of two people who blocked each other only their own row, and one unblock leaves the other's block" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    bens = Block.create!(workspace: community, blocker: ben, blocked: viewer)
    sign_in(viewer)
    get settings_blocks_path
    expect(rows.map(&:first)).to eq([ "Ben Okafor" ])
    sign_in(ben)
    get settings_blocks_path
    expect(rows.map(&:first)).to eq([ "Ana Ruiz" ])

    sign_in(viewer)
    delete settings_block_path(Block.find_by!(blocker: viewer))

    expect(Block.all).to eq([ bens ])
  end

  it "widens a block to every community they share, and narrows it back, telling nobody" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    block = Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    expect { patch settings_block_path(block), params: { block: { everywhere: "1" } } }.not_to change(Noticed::Notification, :count)
    expect(block.reload.everywhere).to be(true)
    expect(flash[:notice]).to eq(I18n.t("settings.blocks.update.everywhere", name: "Ben Okafor"))

    patch settings_block_path(block), params: { block: { everywhere: "0" } }
    expect(block.reload.everywhere).to be(false)
    expect(flash[:notice]).to eq(I18n.t("settings.blocks.update.in_community", name: "Ben Okafor", community: "Lakeside School"))
    expect(response).to redirect_to(settings_blocks_path)
  end

  it "lifts a block" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    block = Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)

    delete settings_block_path(block)

    expect(Block.count).to eq(0)
    expect(flash[:notice]).to eq(I18n.t("settings.blocks.destroy.unblocked", name: "Ben Okafor"))
  end

  it "answers someone else's block, a block of the viewer and an unknown id alike: not found, nothing changed" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    create(:membership, workspace: choir, user: viewer)

    theirs = Block.create!(workspace: community, blocker: ben, blocked: person_in(community, "Dev", "Patel"))
    of_viewer = Block.create!(workspace: community, blocker: ben, blocked: viewer)
    sign_in(viewer)

    answers = [ theirs.id, of_viewer.id, 999_999 ].flat_map do |id|
      patch settings_block_path(id), params: { block: { everywhere: "1" } }
      first = [ response.status, response.location, flash[:alert] ]
      delete settings_block_path(id)
      [ first, [ response.status, response.location, flash[:alert] ] ]
    end

    expect(answers.uniq).to eq([ [ 302, root_url, I18n.t("errors.not_found") ] ])
    expect(Block.where(everywhere: true)).to be_empty
    expect(Block.count).to eq(2)
  end

  it "asks the database the same number of questions for many blocks as for one, everywhere and left-behind ones among them" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    cleo = person_in(choir, "Cleo", "Marsh")
    create(:membership, workspace: choir, user: viewer)

    Block.create!(workspace: community, blocker: viewer, blocked: ben)
    sign_in(viewer)
    one = selects_for(settings_blocks_path)
    Block.create!(workspace: choir, blocker: viewer, blocked: cleo, everywhere: true)
    Block.create!(workspace: community, blocker: viewer, blocked: person_in(community, "Dev", "Patel"))
    rosa = person_in(community, "Rosa", "Lind")
    left_behind = community_with(viewer, rosa, name: "Eastbrook Rowing")
    Block.create!(workspace: left_behind, blocker: viewer, blocked: rosa)
    membership_of(viewer, left_behind).leave!

    expect(selects_for(settings_blocks_path)).to eq(one)
  end

  it "is on the settings menu" do
    community = lakeside
    choir = create(:workspace, name: "Northside Choir")
    viewer = person_in(community, "Ana", "Ruiz")
    create(:membership, workspace: choir, user: viewer)

    sign_in(viewer)

    get settings_blocks_path

    expect(parsed_page.css("a[href='#{settings_blocks_path}']").map { |link| link.text.squish }).to include(I18n.t("settings.sidebar.items.blocks"))
  end
end
