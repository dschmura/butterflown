require "rails_helper"

RSpec.describe "Giving a memory a title, when and where", type: :system, community_members: true, taking_part: true do
  it "asks only for what the author knows, and leads the page and the feed with it" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    fill_in form_text("title_label"), with: "Winter Carnival"
    write_words form_text("words_label"), with: "The whole school, out on the ice."
    expect(page).to have_text(form_text("when.hint")).and have_no_field(form_text("when.around"))
    fill_in form_text("when.year"), with: "1987"
    expect(page).to have_field(form_text("when.around")).and have_no_text(form_text("when.hint"))
    expect(page).to have_no_field(form_text("when.day"))
    select "February", from: form_text("when.part")
    fill_in form_text("when.day"), with: "14"
    expect(page).to have_no_field(form_text("when.around"))
    select I18n.t("memories.moment.seasons.winter"), from: form_text("when.part")
    expect(page).to have_no_field(form_text("when.day"))
    check form_text("when.around")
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

  it "fits a phone on one row, day and all, and keeps a date in the draft" do
    community = lakeside
    sign_in_via_form(member_in(community))

    with_viewport(320, 720) do
      visit new_workspace_memory_path(community)
      fill_in form_text("when.year"), with: "1987"
      select "February", from: form_text("when.part")
      fill_in form_text("when.day"), with: "14"
      tops = [ "year", "part", "day" ].map { |name| find("#memory_moment_attributes_#{name}").rect["y"].round }
      expect(tops.uniq.size).to eq(1)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      wait_for_draft("workspace_#{community.id}:new_memory", store: "session")
      visit new_workspace_memory_path(community)
      click_button I18n.t("form_draft.recover")

      expect(page).to have_field(form_text("when.year"), with: "1987").and have_field(form_text("when.day"), with: "14")
      expect(page).to have_select(form_text("when.part"), selected: "February")
    end
  end

  it "says on each closed row what a saved memory holds, and stays closed" do
    community = lakeside
    author = member_in(community)
    upstream = community_memory(community, author, body: "The regatta.")
    memory = following_memory(community, by: author, to: upstream, comment_rule: "author", content_warning: "Grief", happened: "1988-10-12", place: "The ridge")
    sign_in_via_form(author)

    visit edit_workspace_memory_path(community, memory)

    { "who" => "You", "more" => "Content warning, Fewer can reply, Follows “The regatta.”" }
      .each { |row, answer| expect(form_row(row)).to have_text(answer) }
    expect(page).to have_no_css("[data-memory-row][open]")
    expect(page).to have_field(form_text("when.day"), with: "12").and have_field(form_text("where.label"), with: "The ridge")
    expect_aaa_in_both_themes
    open_form_row "more"
    expect(page).to have_field(form_text("warning_label"), with: "Grief")
    expect_aaa_in_both_themes
  end

  it "takes tags while writing, says them on the row, and shows them on the memory" do
    community = lakeside
    author = member_in(community)
    community_memory(community, author).tag_with("winter", by: author)
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "On the ice."

    open_form_row "tags"
    check "winter"
    fill_in form_text("tags.others_label"), with: "crew, dorm life"
    expect_aaa_in_both_themes
    open_form_row "tags"
    expect(form_row("tags")).to have_text("winter, crew, dorm life")
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-memory-tags]", text: "dorm life")
    expect(Memory.order(:id).last.tags.map(&:name)).to contain_exactly("winter", "crew", "dorm life")
  end

  it "gives back a date it refused, with what was right beside it" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "On the ice."
    fill_in form_text("where.label"), with: "The pond"
    fill_in form_text("when.year"), with: "87"

    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(page).to have_field(form_text("when.year"), with: "87").and have_field(form_text("where.label"), with: "The pond")
    expect_aaa_in_both_themes
  end
end
