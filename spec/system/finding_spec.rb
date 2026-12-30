require "rails_helper"

# Finding people and memories: the community's people and a person's page, the search page and its tags into
# the feed, searching words, and finding an older memory to follow from. /docs/developer/people, /docs/developer/browsing
RSpec.describe "Finding people and memories", type: :system, community_members: true, taking_part: true do
  it "finds a person by name, opens their page, and sees their memories" do
    community = lakeside
    viewer = person_in(community, "Ben", "Okafor")
    cleo = person_in(community, "Cleo", "Marsh", arrived_year: 1994, left_year: 1998)
    person_in(community, "Pat", "Lind")
    community_memory(community, cleo, body: "The boathouse at dawn.")
    sign_in_via_form(viewer)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.people")
    expect(page).to have_css("h1", text: I18n.t("workspaces.people.index.heading"))
    fill_in I18n.t("workspaces.memories.people_filter.label"), with: "nobody"
    expect(page).to have_text(I18n.t("workspaces.memories.people_filter.empty"))
    expect_aaa_in_both_themes
    fill_in I18n.t("workspaces.memories.people_filter.label"), with: "cle"
    expect(page).to have_css("[role=status]", text: I18n.t("workspaces.memories.people_filter.shown_one"))
    expect(page).to have_no_link("Pat Lind")
    expect_aaa_in_both_themes
    click_link "Cleo Marsh"

    expect(page).to have_css("h1", text: "Cleo Marsh")
    expect(page).to have_text(I18n.t("workspaces.people.years.both", arrived: "1994", left: "1998"))
    expect(page).to have_css("[data-memory-card]", text: "The boathouse at dawn.")
    expect_aaa_in_both_themes
  end

  it "goes from the search page to a tag and sees its memories in the feed" do
    stub_const("Workspaces::SearchesController::TAGS_IN_SIGHT", 1)
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    musical = community_memory(community, author, body: "Opening night of the spring musical.")
    musical.tag_with("Spring Musical", by: author)
    2.times { tagged_memory(community, author, "Regatta") }
    sign_in_via_form(author)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.search")
    expect(page).to have_css("h1", text: I18n.t("workspaces.searches.show.heading"))
    expect(page).to have_link("Regatta")
    find("summary", text: I18n.t("workspaces.searches.show.more_tags", count: 1)).click
    fill_in I18n.t("workspaces.searches.tag_filter.label"), with: "spring"
    expect(page).to have_css("[role=status]", text: I18n.t("workspaces.searches.tag_filter.shown_one"))
    expect_aaa_in_both_themes
    click_link "Spring Musical"

    expect(page).to have_css("[data-feed-filter] h2", text: I18n.t("workspaces.memories.index.filtered.heading", tags: "Spring Musical"))
    expect(page).to have_css("[data-memory-card]", count: 1)
    expect_aaa_in_both_themes
  end

  it "searches the words, lands on the results, and finds them read out" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    community_memory(community, author, body: "The regatta, in the rain.")
    sign_in_via_form(author)
    visit workspace_search_path(community)

    expect(page).to have_css("h1", text: I18n.t("workspaces.searches.show.heading"))
    expect(page).to have_no_css("html[data-turbo-preview]")
    fill_in I18n.t("workspaces.searches.form.label"), with: "regatta"
    click_button I18n.t("workspaces.searches.form.submit")

    expect(page).to have_css("#search-results-heading:focus", text: "with “regatta”")
    expect(page).to have_css("mark", text: "regatta")
    expect(page).to have_css("[data-memory-card]", text: "The regatta, in the rain.")
    expect_aaa_in_both_themes
  end

  it "finds a person by name from the search page, and lands on them before the memories" do
    community = lakeside
    ana = person_in(community, "Ana", "Snowden", arrived_year: 1985, left_year: 1989)
    community_memory(community, ana, body: "It was snowing, and the bell went anyway.")
    sign_in_via_form(person_in(community, "Ben", "Okafor"))
    visit workspace_search_path(community)

    fill_in I18n.t("workspaces.searches.form.label"), with: "snow"
    find_field(I18n.t("workspaces.searches.form.label")).send_keys(:enter)

    expect(page).to have_css("h2:focus", text: I18n.t("workspaces.searches.show.people"))
    expect(page).to have_css("mark", text: "snow")
    expect_aaa_in_both_themes
    within("[data-found-people]") { click_link "Ana Snowden" }
    expect(page).to have_css("h1", text: "Ana Snowden")
  end

  it "finds an older memory to follow from by its words, past the newest the form lists" do
    stub_const("Memory::Linking::PICKER_LIMIT", 1)
    community = lakeside
    writer = person_in(community, "Ben", "Okafor")
    older = travel_to(2.days.ago) { community_memory(community, writer, body: "The spring regatta, in the rain.") }
    community_memory(community, writer, body: "Lunch on the lawn.")
    sign_in_via_form(writer)
    visit new_workspace_memory_path(community)

    in_form_row("more") do
      expect(page).to have_no_select(I18n.t("workspaces.memories.form.follows.label"), with_options: [ /regatta/ ])
      fill_in I18n.t("workspaces.follow_choices.label"), with: "regatta"
      expect(page).to have_css("[role=status]", text: I18n.t("workspaces.follow_choices.found", count: 1))
      find_field(I18n.t("workspaces.memories.form.follows.label")).find("option", text: /regatta/).select_option
      expect(page).to have_field(I18n.t("workspaces.follow_choices.label"), with: "regatta")
      expect_aaa_in_both_themes
    end
    write_words I18n.t("workspaces.memories.form.words_label"), with: "The dinner after."
    choose_audience "community"
    click_button I18n.t("workspaces.memories.form.audience_line.save_community")

    expect(page).to have_css("[data-follows-from]")
    expect(Memory.order(:id).last.follows_memory_id).to eq(older.id)
  end
end
