require "rails_helper"

# Naming who was there while writing a memory. /docs/developer/screens
RSpec.describe "Who was there", type: :system, community_members: true, taking_part: true do
  def who = find("[data-memory-row='who']")

  def audience_line = find("[data-save-bar] [data-memory-audience-target='line']")

  it "names members and others, says beside the writing that they'll see it, and shows them on the memory" do
    community = lakeside
    author = member_in(community)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    community.memberships.find_by(user: ana).update!(mention_setting: "okay")
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "The regatta, in the rain."
    choose_audience("specific_people") { |dialog| dialog.check ben.full_name }

    in_form_row("who") do |dialog|
      dialog.fill_in I18n.t("workspaces.memories.people_filter.label"), with: "ana"
      dialog.check ana.full_name
      dialog.fill_in form_text("who.others_label"), with: "Old Mr Hale"
      expect_aaa_in_both_themes
    end
    expect(who.all("li", count: 3).map(&:text)).to match([ /You\z/, /\AAR\s+Ana Ruiz\z/, /\AOH\s+Old Mr Hale\z/ ])
    expect(audience_line).to have_text(form_text("audience_line.and_named", line: "You and Ben Okafor will see this", names: "Ana Ruiz"))
    expect_aaa_in_both_themes
    click_button form_text("audience_line.save_people", names: "Ben Okafor and Ana Ruiz")

    expect(page).to have_css("[data-memory-who]", text: "Ana Ruiz")
    expect(page).to have_css("[data-memory-who]", text: "Old Mr Hale")
    expect(Memory.visible_to(ana).count).to eq(1)
  end

  it "asks for people until there is someone besides the author" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    change = "#{form_text("change")} #{form_text("who.heading")}"

    expect(who).to have_css("li", text: "You")
    expect(who).to have_css("button", exact_text: form_text("who.add"))
    in_form_row("who") { |dialog| dialog.uncheck form_text("who.author_was_there") }
    expect(who).to have_css("li", text: form_text("row_answers.not_you"))
    expect(who).to have_css("button", exact_text: form_text("who.add"))
    in_form_row("who") { |dialog| dialog.check ana.full_name }
    expect(who).to have_css("button", exact_text: change, normalize_ws: true)
    in_form_row("who") { |dialog| dialog.uncheck ana.full_name }

    expect(who).to have_css("button", exact_text: form_text("who.add"))
  end

  it "leaves the form as it was until the dialog closes, however it is closed" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    choose_audience "community"
    expect(audience_line).to have_text(form_text("audience_line.community"))
    before = [ audience_line.text, "You" ]
    on_the_form = -> { [ audience_line.text, who.all("li [data-words]").map(&:text).join(", ") ] }

    in_form_row("who") do |dialog|
      dialog.check ana.full_name
      dialog.fill_in form_text("who.others_label"), with: "Old Mr Hale"
      expect(on_the_form.call).to eq(before)
    end
    expect(who).to have_css("li", text: "Old Mr Hale")
    who.find("button[aria-haspopup=dialog]").click
    opened_form_dialog("memory-who-dialog").fill_in form_text("who.others_label"), with: "Cook"
    expect(who).to have_no_css("li", text: "Cook")
    page.send_keys(:escape)

    expect(who).to have_css("li", text: "Cook")
    expect(who).to have_no_css("li", text: "Old Mr Hale")
  end

  it "steps aside while the memory is anonymous" do
    community = lakeside
    community.update!(anonymous_posting: true)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    choose_audience("specific_people") { |dialog| dialog.check ben.full_name }
    in_form_row("who") { |dialog| dialog.check ana.full_name }

    in_the_audience do |dialog|
      dialog.check form_text("anonymous_label")
      expect(who).to have_css("li", text: ana.full_name)
    end
    expect(audience_line).to have_no_text(ana.full_name)
    expect(page).to have_text(form_text("who.anonymous"))
    expect(who).to have_no_css("li").and have_no_button
    expect_aaa_in_both_themes
    in_the_audience { |dialog| dialog.uncheck form_text("anonymous_label") }

    expect(who).to have_css("li", text: ana.full_name)
    expect(audience_line).to have_text(ana.full_name)
  end

  it "comes back with the names when a draft is recovered" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    fill_in form_text("title_label"), with: "The regatta"
    in_form_row("who") do |dialog|
      dialog.check ana.full_name
      dialog.fill_in form_text("who.others_label"), with: "Old Mr Hale"
    end
    wait_for_draft("workspace_#{community.id}:new_memory", store: "session")

    visit new_workspace_memory_path(community)
    click_button I18n.t("form_draft.recover")

    [ "You", "Ana Ruiz", "Old Mr Hale" ].each { |name| expect(who).to have_css("li", text: name) }
    in_form_row("who") do |dialog|
      expect(dialog).to have_checked_field(ana.full_name)
      expect(dialog).to have_field(form_text("who.others_label"), with: "Old Mr Hale")
    end
  end

  it "says beside its name that the author wasn't there, from a recovered draft too" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    fill_in form_text("title_label"), with: "The regatta"
    wait_for_draft("workspace_#{community.id}:new_memory", store: "session")
    visit new_workspace_memory_path(community)
    click_button I18n.t("form_draft.recover")

    expect(page).to have_field(form_text("title_label"), with: "The regatta")
    expect(who).to have_text("You")

    in_form_row("who") { |dialog| dialog.uncheck form_text("who.author_was_there") }
    fill_in form_text("title_label"), with: "The regatta, as told to me"
    wait_for_draft("workspace_#{community.id}:new_memory", store: "session")
    visit new_workspace_memory_path(community)
    click_button I18n.t("form_draft.recover")

    expect(who).to have_text(form_text("row_answers.not_you"))
    in_form_row("who") { |dialog| expect(dialog).to have_unchecked_field(form_text("who.author_was_there")) }
  end

  it "names the others alone when the author heard about it" do
    community = lakeside
    ana = person_in(community, "Ana", "Ruiz")
    community.memberships.find_by(user: ana).update!(mention_setting: "okay")
    author = member_in(community)
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "The regatta, as told to me."
    choose_audience "community"

    in_form_row("who") do |dialog|
      dialog.check ana.full_name
      expect(dialog).to have_checked_field(form_text("who.author_was_there"))
      dialog.uncheck form_text("who.author_was_there")
    end
    click_button form_text("audience_line.save_community")

    expect(page).to have_css("[data-memory-who]", text: "Ana Ruiz")
    expect(page).to have_no_css("[data-memory-who] li", text: author.full_name)
  end

  it "keeps what a keyboard is on clear of the save button a phone holds in view" do
    sign_in_via_form(member_in(lakeside))
    covered = <<~JS
      (() => {
        const on = document.activeElement, bar = document.querySelector("#memory-draft-form .sticky")
        if (!on.closest("#memory-draft-form") || bar.contains(on)) return null
        const box = on.getBoundingClientRect(), foot = bar.getBoundingClientRect()
        return box.bottom > foot.top + 1 && box.top < foot.bottom ? on.outerHTML.slice(0, 120) : null
      })()
    JS

    with_viewport(390, 700) do
      visit new_workspace_memory_path(Workspace.find_by!(name: "Lakeside School"))
      click_button I18n.t("cookie_consent.reject_non_essential")
      hidden = Array.new(45) { page.send_keys(:tab) && page.evaluate_script(covered) }.compact

      expect(page.evaluate_script("getComputedStyle(document.querySelector('#memory-draft-form .sticky')).position")).to be_in(%w[sticky static])
      expect(hidden).to be_empty
    end
  end

  it "shows the whole dialog when its list is long" do
    community = lakeside
    9.times { |n| person_in(community, "Ana", "Ruiz #{n}") }
    sign_in_via_form(member_in(community))

    with_viewport(1440, 700) do
      visit new_workspace_memory_path(community)
      in_form_row("who") do
        expect(page.evaluate_script("(({ scrollHeight, clientHeight }) => scrollHeight - clientHeight)(document.querySelector('#memory-who-dialog'))")).to eq(0)
      end
    end
  end

  it "fits a phone" do
    community = lakeside
    person_in(community, "Ana", "Ruiz")
    sign_in_via_form(member_in(community))

    with_viewport(320, 700) do
      visit new_workspace_memory_path(community)
      in_form_row("who") do |dialog|
        expect(dialog).to have_field(form_text("who.others_label"))
        expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
        panel = page.evaluate_script("(({ left, right, bottom }) => [left, innerWidth - right, innerHeight - bottom])(document.querySelector('#memory-who-dialog [data-modal-target=panel]').getBoundingClientRect())")
        expect(panel.map(&:round)).to eq([ 0, 0, 0 ])
      end
    end
  end
end
