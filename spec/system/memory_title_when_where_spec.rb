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

  it "clears the whole date in one press, once there is some of one" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_no_button(form_text("when.clear"))

    select "February", from: form_text("when.part")
    expect(page).to have_button(form_text("when.clear"))
    fill_in form_text("when.year"), with: "1987"
    fill_in form_text("when.day"), with: "14"
    expect_aaa_in_both_themes
    click_button form_text("when.clear")

    expect(page).to have_field(form_text("when.year"), with: "", focused: true)
    expect(page).to have_field(form_text("when.part"), with: "")
    expect(page).to have_no_field(form_text("when.day"))
    expect(page).to have_no_button(form_text("when.clear"))
    select "February", from: form_text("when.part")
    expect(page).to have_field(form_text("when.day"), with: "")
  end

  it "clears what was wrong with a date along with it, and that it was around then" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    fill_in form_text("when.year"), with: "198"
    check form_text("when.around")
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_css("[data-date-fields-target='error']")
    expect(page).to have_css("[data-year][aria-invalid='true']")

    click_button form_text("when.clear")

    expect(page).to have_no_css("[data-date-fields-target='error']")
    expect(page).to have_css("[data-year][aria-invalid='false']:focus")
    described = find("[data-year]")["aria-describedby"].split
    expect(described).to all(satisfy { |id| page.has_css?("##{id}", visible: :all) })
    fill_in form_text("when.year"), with: "1990"
    expect(page).to have_unchecked_field(form_text("when.around"))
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

  it "shows what a saved memory holds, with nothing to open" do
    community = lakeside
    author = member_in(community)
    upstream = community_memory(community, author, body: "The regatta.")
    memory = following_memory(community, by: author, to: upstream, comment_rule: "author", content_warning: "Grief", happened: "1988-10-12", place: "The ridge")
    sign_in_via_form(author)

    visit edit_workspace_memory_path(community, memory)

    expect(form_row("who")).to have_css("li", text: "You")
    expect(form_row("more").all("li").map(&:text)).to match([ "Content warning", "Fewer can reply", a_string_starting_with("Follows “The regatta.”") ])
    expect(page).to have_field(form_text("when.day"), with: "12").and have_field(form_text("where.label"), with: "The ridge")
    expect_aaa_in_both_themes
    in_form_row("more") do |dialog|
      expect(dialog).to have_field(form_text("warning_label"), with: "Grief")
      expect_aaa_in_both_themes
    end
  end

  it "takes tags while writing, shows them on the form, and then on the memory" do
    community = lakeside
    author = member_in(community)
    community_memory(community, author).tag_with("winter", by: author)
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "On the ice."

    expect(form_row("tags")).to have_button(form_text("tags.add"))
    in_form_row("tags") do |dialog|
      dialog.check "winter"
      dialog.fill_in form_text("tags.others_label"), with: "crew, dorm life"
      expect_aaa_in_both_themes
    end
    expect(form_row("tags").all("li").map(&:text)).to eq([ "winter", "crew", "dorm life" ])
    expect(form_row("tags")).to have_button("#{form_text("change")} #{form_text("tags.heading")}")
    expect(page.evaluate_script("document.activeElement === document.querySelector('[data-memory-row=tags] button')")).to be(true)
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-memory-tags]", text: "dorm life")
    expect(Memory.order(:id).last.tags.map(&:name)).to contain_exactly("winter", "crew", "dorm life")
  end

  it "is done with a dialog on Enter, and leads from a refused save to what is in one" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "On the ice."
    form_row("tags").click_button form_text("tags.add")
    find_field(form_text("tags.label")).send_keys("a" * 61, :enter)
    expect(page).to have_no_css("dialog[open]")
    expect(form_row("tags")).to have_css("li", text: "a" * 61)
    expect(page).to have_no_css("[data-slot='error-summary']")
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(form_row("tags")).to have_css("[data-faults]")
    find("[data-slot='error-summary'] a").click
    expect(page).to have_css("#memory-tags-dialog[open] #memory_tag_others:focus")
    expect_aaa_in_both_themes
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
