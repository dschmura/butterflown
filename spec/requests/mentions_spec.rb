require "rails_helper"

# My mentions: every mention of the signed-in person, by state, to approve, take their name off, or put it back.
# /docs/developer/mentions
RSpec.describe "My mentions", type: :request, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:author) { member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz")) }
  let(:me) { member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park")) }
  let(:memory) { community_memory(community, author, body: "The spring regatta.") }

  def mention_me(on: memory) = on.resources.first.mention(by: author, person: me).tap { |mention| expect(mention).to be_persisted }

  def section(key) = parsed_page.at_css("[data-mentions-section='#{key}']")

  it "asks a signed-out visitor to sign in" do
    get mentions_path
    expect(response).to redirect_to(new_session_path)
  end

  it "lists each mention under its state, saying whose memory and where" do
    waiting = mention_me
    shown = mention_me(on: community_memory(community, author, body: "The bus home.")).tap(&:approve!)
    taken_off = mention_me(on: community_memory(community, author, body: "Prom night.")).tap(&:unname!)
    sign_in(me)

    get mentions_path

    expect(section("pending").at_css("[data-mention='#{waiting.id}']").text).to include("Ana Ruiz", "Lakeside School", "The spring regatta.")
    expect(section("approved").at_css("[data-mention='#{shown.id}']")).to be_present
    expect(section("unnamed").at_css("[data-mention='#{taken_off.id}']")).to be_present
  end

  it "leaves out a mention by someone they blocked, and it can't be answered" do
    adder = member_in(community, user: create(:user, first_name: "Dev", last_name: "Shah"))
    by_adder = memory.resources.first.mention(by: adder, person: me)
    kept = mention_me(on: community_memory(community, author, body: "The bus home."))
    Block.create!(workspace: community, blocker: me, blocked: adder)
    sign_in(me)

    get mentions_path

    expect(parsed_page.at_css("[data-mention='#{by_adder.id}']")).to be_nil
    expect(parsed_page.at_css("[data-mention='#{kept.id}']")).to be_present

    patch mention_path(by_adder), params: { answer: "approve" }

    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    expect(by_adder.reload).to be_pending
  end

  it "says so when nobody has mentioned them" do
    sign_in(me)

    get mentions_path

    expect(parsed_page.text).to include(I18n.t("mentions.index.none"))
  end

  it "leaves out a mention on a memory they can no longer see" do
    mention = mention_me
    memory.update!(visibility: "only_me")
    sign_in(me)

    get mentions_path

    expect(parsed_page.at_css("[data-mention='#{mention.id}']")).to be_nil
  end

  it "approves a mention, takes the name off, and puts it back" do
    mention = mention_me
    sign_in(me)

    patch mention_path(mention), params: { answer: "approve" }
    expect(response).to redirect_to(mentions_path)
    expect(flash[:notice]).to eq(I18n.t("mentions.update.approve", credit: "Ana Ruiz"))
    expect(flash[:focus]).to eq("mentions-approved")
    expect(mention.reload).to be_approved

    patch mention_path(mention), params: { answer: "unname" }
    expect(flash[:notice]).to eq(I18n.t("mentions.update.unname", credit: "Ana Ruiz"))
    expect(flash[:focus]).to eq("mentions-unnamed")
    expect(mention.reload).to be_unnamed

    patch mention_path(mention), params: { answer: "restore" }
    expect(flash[:notice]).to eq(I18n.t("mentions.update.restore", credit: "Ana Ruiz"))
    expect(mention.reload).to be_approved
  end

  it "refuses an answer that isn't one of the three" do
    mention = mention_me
    sign_in(me)

    patch mention_path(mention), params: { answer: "delete" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(mention.reload).to be_pending
  end

  it "never answers someone else's mention, and says no more than for one that doesn't exist" do
    mention = mention_me
    sign_in(member_in(community))

    patch mention_path(mention), params: { answer: "unname" }

    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    expect(mention.reload).to be_pending
  end

  it "shows the mentions waiting for them on My Butterflown, with the way to answer" do
    mention_me
    mention_me(on: community_memory(community, author, body: "The bus home."))
    sign_in(me)

    get home_path

    waiting = parsed_page.at_css("[data-home-section='mentions']")
    expect(waiting.text).to include(I18n.t("homes.needs_you.mentions.waiting", count: 2))
    expect(waiting.at_css("a[href='#{mentions_path}']")).to be_present
  end
end
