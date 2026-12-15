require "rails_helper"

# Learning who wrote an anonymous memory: only through an open item about it, only by an admin handling it, only with
# a reason, logged, and shown to that admin alone. /docs/developer/moderation
RSpec.describe "Revealing an anonymous author", type: :request, community_members: true, taking_part: true do
  def reveal(item, reason: "To ask them to take the name out.", community:)
    post workspace_moderation_flag_reveal_path(community, item), params: { author_reveal: { reason: reason } }
  end

  it "never names the author on the item's page before a reveal" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "It accuses someone.")

    sign_in(pat)

    get workspace_moderation_flag_path(community, flag)

    expect(response.body).not_to include("Ana Ruiz")
    expect(parsed_page.at_css("a[href='#{new_workspace_moderation_flag_reveal_path(community, flag)}']")).to be_present
  end

  it "asks for a reason, then records the reveal and names the author to that admin alone" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "It accuses someone.")

    sign_in(pat)

    reveal(flag, reason: " ", community:)
    expect(response).to have_http_status(:unprocessable_content)
    expect(AuthorReveal.count).to eq(0)

    reveal(flag, community:)
    expect(response).to redirect_to(workspace_moderation_flag_path(community, flag))
    expect(flash[:notice]).to eq(I18n.t("workspaces.moderation.reveals.done"))
    expect(AuthorReveal.sole).to have_attributes(revealed_by: pat, revealed_author: ana, reason: "To ask them to take the name out.")
    expect(ActivityLog.where(action: "author_reveal.created").sole.actor).to eq(pat)

    follow_redirect!
    expect(parsed_page.at_css("[data-revealed]").text).to include("Ana Ruiz")
    expect(parsed_page.at_css("[data-others-reveal]")).to be_nil
    expect(parsed_page.at_css("a[href='#{new_workspace_moderation_flag_reveal_path(community, flag)}']")).to be_nil

    sign_in(sam)
    get workspace_moderation_flag_path(community, flag)
    expect(response.body).not_to include("Ana Ruiz")
    expect(parsed_page.at_css("[data-others-reveal]").text.squish).to eq(I18n.t("workspaces.moderation.status.revealed_by_other",
      name: "Pat Lind", date: I18n.l(AuthorReveal.sole.created_at.to_date, format: :long), reason: "To ask them to take the name out."))
  end

  it "doesn't log a second reveal by the same admin through the same item" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "It accuses someone.")

    sign_in(pat)
    reveal(flag, community:)

    get new_workspace_moderation_flag_reveal_path(community, flag)
    expect(response).to redirect_to(workspace_moderation_flag_path(community, flag))
    reveal(flag, community:)
    expect(AuthorReveal.count).to eq(1)
  end

  it "goes through a request about the author's own words, too" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)

    request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: ben, reason: "x")
    sign_in(pat)

    post workspace_moderation_removal_request_reveal_path(community, request), params: { author_reveal: { reason: "To relay it." } }

    expect(AuthorReveal.sole).to have_attributes(moderation_item: request, revealed_author: ana)
  end

  it "is refused on a closed item, a named memory, someone else's reflection and an item the admin raised" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)

    named = Flag.create!(flaggable: community_memory(community, ana, body: "Named."), flagger: ben, reason: "x")
    reflection = anonymous.add_reflection(by: person_in(community, "Cleo", "Marsh"), body: "I was there too.")
    on_reflection = Flag.create!(flaggable: reflection, flagger: ben, reason: "x")
    closed = Flag.create!(flaggable: anonymous, flagger: person_in(community, "Dev", "Shah"), reason: "x").tap { |item| item.resolve!("kept", by: sam) }
    own = Flag.hide_directly!(anonymous, by: pat, reason: "Harmful.")
    sign_in(pat)

    refused = [ 302, workspace_url(community.slug), I18n.t("errors.not_authorized") ]
    not_found = [ 302, root_url, I18n.t("errors.not_found") ]
    expected = { named => refused, on_reflection => refused, closed => refused, own => not_found }

    expect(expected.keys.to_h { |item| [ item, answer_of { reveal(item, community:) } ] }).to eq(expected)
    expect(AuthorReveal.count).to eq(0)
  end

  it "is refused through a request about someone else's reflection on the anonymous memory" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)

    reflection = anonymous.add_reflection(by: person_in(community, "Cleo", "Marsh"), body: "I was there too.")
    request = RemovalRequest.create!(memory_resource: reflection, requester: ben, recipients: "admins", reason: "x")
    sign_in(pat)

    get workspace_moderation_removal_request_path(community, request)
    expect(parsed_page.at_css("a[href='#{new_workspace_moderation_removal_request_reveal_path(community, request)}']")).to be_nil
    post workspace_moderation_removal_request_reveal_path(community, request), params: { author_reveal: { reason: "x" } }

    expect_refused_on_community_page(community)
    expect(AuthorReveal.count).to eq(0)
  end

  it "is never offered to a community's only admin through their own direct hide, which they decide" do
    community = lakeside
    person_in(community, "Sam", "Hale", :admin)

    solo = create(:workspace, name: "Northside Choir", anonymous_posting: true, max_members: 10)
    lee = person_in(solo, "Lee", "Park", :admin)
    written = community_memory(solo, person_in(solo, "Rosa", "Vale"), body: "The choir trip.", anonymous: true)
    own = Flag.hide_directly!(written, by: lee, reason: "Harmful.")
    sign_in(lee)

    get workspace_moderation_flag_path(solo, own)
    expect(parsed_page.at_css("[data-outcome-form]")).to be_present
    expect(parsed_page.at_css("a[href='#{new_workspace_moderation_flag_reveal_path(solo, own)}']")).to be_nil
    post workspace_moderation_flag_reveal_path(solo, own), params: { author_reveal: { reason: "x" } }

    expect(AuthorReveal.count).to eq(0)
  end

  it "is not found by an admin the item is routed past" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "It accuses someone.")

    Block.create!(workspace: community, blocker: ben, blocked: pat)
    sign_in(pat)

    expect(answer_of { reveal(flag, community:) }).to eq([ 302, root_url, I18n.t("errors.not_found") ])
    expect(AuthorReveal.count).to eq(0)
  end

  it "keeps reveals to a few an hour" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    with_real_rate_limits
    items = Array.new(ModerationItems::REVEALS_AN_HOUR + 1) do |n|
      Flag.create!(flaggable: community_memory(community, ana, body: "Year #{n}.", anonymous: true), flagger: ben, reason: "x")
    end
    sign_in(pat)

    items.first(ModerationItems::REVEALS_AN_HOUR).each { |item| reveal(item, community:) }
    expect(AuthorReveal.count).to eq(ModerationItems::REVEALS_AN_HOUR)

    reveal(items.last, community:)
    expect(flash[:alert]).to eq(I18n.t("workspaces.moderation.reveals.rate_limited"))
    expect(AuthorReveal.count).to eq(ModerationItems::REVEALS_AN_HOUR)
  end
end
