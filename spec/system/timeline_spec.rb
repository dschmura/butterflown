require "rails_helper"

RSpec.describe "A community's timeline", type: :system, community_members: true, taking_part: true do
  it "goes from the community's page to a year, on to a later one, and to those with no date" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    carnival(community, author)
    community_memory(community, author, title: "The spring regatta").update!(happened: "1995-05")
    community_memory(community, author, title: "Dinner on the hill")
    community_memory(community, author, title: "Snow in the yard").update!(happened: "2001")
    sign_in_via_form(member_in(community))
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.timeline")
    expect(page).to have_css("h2", text: "1987")
    expect(page).to have_css("h3", text: "Winter Carnival")
    expect_aaa_in_both_themes

    click_link "Later: 1995"
    expect(page).to have_css("h3", text: "The spring regatta")
    expect(page).to have_no_css("h3", text: "Winter Carnival")
    expect(page).to have_css("#timeline-year-heading:focus", text: "1995")

    find("[data-timeline-ruler] [data-year='1998']").click
    expect(page).to have_css("#timeline-year-heading:focus", text: "1998")
    expect(page).to have_text(I18n.t("workspaces.timelines.show.none_in_year", year: 1998))
    expect_aaa_in_both_themes

    within("[data-timeline-years]") { click_link "No date" }
    expect(page).to have_css("h3", text: "Dinner on the hill")
    expect_aaa_in_both_themes
  end

  it "scrolls the ruler sideways on a phone, with the year shown in sight and every year wide enough to press" do
    community = lakeside
    author = member_in(community)
    (1980..1994).each { |year| community_memory(community, author).update!(happened: year.to_s) }
    sign_in_via_form(member_in(community))
    cdp_resize(390, 844)

    visit workspace_timeline_path(community, year: "1993")

    expect(page).to have_css("[data-timeline-ruler] [aria-current='page'][data-year='1993']")
    tops, narrowest, left, right = page.evaluate_script(<<~JS)
      (() => {
        const boxes = [...document.querySelectorAll("[data-timeline-ruler] [data-year]")].map((year) => year.getBoundingClientRect())
        const shown = document.querySelector("[data-timeline-ruler] [aria-current='page']").getBoundingClientRect()
        return [new Set(boxes.map((box) => box.top)).size, Math.min(...boxes.map((box) => box.width)), shown.left, shown.right]
      })()
    JS
    expect(tops).to eq(1)
    expect(narrowest).to be >= 44
    expect(left).to be >= 0
    expect(right).to be <= 390
    expect(page.evaluate_script("[...document.querySelectorAll('[data-decade]')].find((name) => name.textContent === '1980s').getBoundingClientRect().right")).to be < left
    page.execute_script("document.querySelector('[data-timeline-ruler]').scrollLeft -= 200")
    expect(page.evaluate_script("[...document.querySelectorAll('[data-decade]')].find((name) => name.textContent === '1980s').getBoundingClientRect().left")).to be >= 0
    expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    expect_aaa_in_both_themes
  end

  it "fits forty years across a computer's screen, evenly" do
    community = lakeside
    author = member_in(community)
    [ 40, 2, 1 ].each { |years| community_memory(community, author).update!(happened: years.years.ago.year.to_s) }
    sign_in_via_form(member_in(community))

    with_viewport(1200, 900) do
      visit workspace_timeline_path(community)
      widths, overflow = page.evaluate_script(<<~JS)
        (() => {
          const ruler = document.querySelector("[data-timeline-ruler]")
          return [[...ruler.querySelectorAll("[data-year]")].map((year) => year.getBoundingClientRect().width), ruler.scrollWidth - ruler.clientWidth]
        })()
      JS
      expect(widths.max - widths.min).to be < 1
      expect(widths.min).to be >= 24
      expect(overflow).to eq(0)

      expect_aaa_in_both_themes
    end
  end

  it "is worked with the keyboard like a slider: arrows choose a year, Enter goes to it" do
    community = lakeside
    community_memory(community, member_in(community)).update!(happened: "1986")
    sign_in_via_form(member_in(community))
    visit workspace_timeline_path(community)
    ruler = find("[role='slider']")
    chosen = -> { ruler["aria-valuetext"] }
    expect(chosen.call).to eq("1986, 1 memory")

    ruler.send_keys(:right)
    expect(chosen.call).to eq(I18n.t("workspaces.timelines.show.year_without", year: 1987))
    ruler.send_keys(:page_up, :left)
    expect(chosen.call).to eq(I18n.t("workspaces.timelines.show.year_without", year: 1996))
    expect(page).to have_css("[data-timeline-ruler] [data-year='1996'][data-chosen]")
    expect(page).to have_css("h2", text: "1986")
    expect_aaa_in_both_themes
    ruler.send_keys(:end, :right)
    expect(ruler["aria-valuenow"]).to eq(Date.current.year.to_s)
    ruler.send_keys(:home, :enter)

    expect(page).to have_css("#timeline-year-heading:focus", text: "1984")
  end

  it "offers the years as a list without script" do
    community = lakeside
    community_memory(community, member_in(community)).update!(happened: "1986")
    sign_in_via_form(member_in(community))
    visit workspace_timeline_path(community)

    expect(page).to have_no_field(I18n.t("workspaces.timelines.show.go_to_year"))
    expect(page).to have_css("form.noscript\\:flex select", visible: :all)
  end

  it "adds a memory from an empty year, which the form already has" do
    community = lakeside
    community_memory(community, member_in(community)).update!(happened: "1986")
    sign_in_via_form(member_in(community))
    visit workspace_timeline_path(community)

    find("[data-timeline-ruler] [data-year='1994']").click
    click_link I18n.t("workspaces.timelines.show.add_from", year: 1994)
    expect(page).to have_field(form_text("when.year"), with: "1994")
    write_words form_text("words_label"), with: "The new boathouse opened."
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.order(:id).last.happened).to eq("1994")
  end
end
