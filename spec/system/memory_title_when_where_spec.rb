require "rails_helper"

RSpec.describe "Giving a memory a title, when and where", type: :system, community_members: true do
  def open_row(key) = find("summary", text: form_text(key), exact_text: true).click

  it "asks only for what the author knows, and leads the page and the feed with it" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    fill_in form_text("title_label"), with: "Winter Carnival"
    write_words form_text("words_label"), with: "The whole school, out on the ice."
    open_row "when.heading"
    expect(page).to have_field(form_text("when.year")).and have_no_field(form_text("when.day"), type: "date")
    choose form_text("when.precisions.day")
    expect(page).to have_field(form_text("when.day"), type: "date").and have_no_field(form_text("when.year"), type: "text")
    choose form_text("when.precisions.season")
    select I18n.t("memories.moment.seasons.winter"), from: "memory_moment_attributes_season"
    fill_in "memory_moment_attributes_year", with: "1987"
    check form_text("when.around")
    open_row "where.heading"
    fill_in form_text("where.label"), with: "The pond"
    expect_aaa_in_both_themes
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("h1", text: "Winter Carnival")
    expect(page).to have_css("[data-memory-when-where]", text: "Around winter 1987")
    expect_aaa_in_both_themes
    Memory.sole.update!(visibility: "community")
    visit workspace_path(community)
    expect(page).to have_css("h3", text: "Winter Carnival")
    expect_aaa_in_both_themes
  end

  it "fits a phone, and opens the rows a recovered draft fills" do
    community = lakeside
    sign_in_via_form(member_in(community))

    with_viewport(320, 720) do
      visit new_workspace_memory_path(community)
      open_row "when.heading"
      choose form_text("when.precisions.month")
      select "February", from: "memory_moment_attributes_month"
      fill_in "memory_moment_attributes_year", with: "1987"
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      wait_for_draft("workspace_#{community.id}:new_memory", store: "session")
      visit new_workspace_memory_path(community)
      expect(page).to have_no_field("memory_moment_attributes_year")
      click_button I18n.t("form_draft.recover")

      expect(page).to have_field("memory_moment_attributes_year", with: "1987")
      expect(page).to have_select("memory_moment_attributes_month", selected: "February")
      expect(page).to have_no_field("memory_place")
    end
  end
end
