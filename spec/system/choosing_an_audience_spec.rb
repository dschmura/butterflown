require "rails_helper"

RSpec.describe "Choosing who sees a memory", type: :system, community_members: true, taking_part: true do
  def line(key, **) = form_text("audience_line.#{key}", **)
  def bar = find("[data-save-bar]")

  it "says who will see it beside the save button and on it, as the choice changes" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    expect(bar).to have_text(line("only_me"))
    expect(page).to have_button(line("save_only_me"))
    expect(page).to have_no_button(form_text("save_draft"))
    expect_aaa_in_both_themes
    choose_audience "community"

    expect(bar).to have_text(line("community"))
    expect(page).to have_css("#memory-audience [role=status]", text: line("community"), visible: :all)
    expect(page).to have_button(line("save_community"))
    expect(page).to have_button(form_text("save_draft"))
    in_the_audience do |dialog|
      dialog.check form_text("guests_label")
      expect_aaa_in_both_themes
    end
    expect(bar).to have_text(line("community_and_guests"))
    expect_aaa_in_both_themes
  end

  it "changes the save bar once the dialog closes, not while someone is choosing" do
    sign_in_via_form(member_in(lakeside))
    visit new_workspace_memory_path(Workspace.find_by!(name: "Lakeside School"))
    on_the_bar = -> { bar.find("[data-memory-audience-target='line']").text }

    choose_audience("community") do |dialog|
      expect(dialog).to have_field(form_text("guests_label"))
      expect(dialog).to have_css("[role=status]", text: line("community"), visible: :all)
      expect(on_the_bar.call).to eq(line("only_me"))
      expect(page).to have_button(line("save_only_me"))
    end

    expect(page).to have_button(line("save_community"))
    expect(on_the_bar.call).to eq(line("community"))
  end

  it "names the people picked, and asks for someone until there is one" do
    community = lakeside
    author = member_in(community)
    person_in(community, "Ben", "Lund")
    person_in(community, "Cleo", "Park")
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    choose_audience("specific_people") { |dialog| expect(dialog).to have_no_field(form_text("guests_label")) }
    expect(bar).to have_text(line("nobody_yet"))
    expect(page).to have_button(line("save_nobody_yet"), exact: true)
    in_the_audience do |dialog|
      dialog.check "Ben Lund"
      dialog.check "Cleo Park"
    end

    expect(bar).to have_text("You, Ben Lund, and Cleo Park will see this")
    expect(page).to have_button("Share with Ben Lund and Cleo Park")
  end

  it "offers an invitation instead of specific people while there is no one to pick, to someone who may invite" do
    community = lakeside
    sign_in_via_form(member_in(community, :admin))
    visit new_workspace_memory_path(community)

    in_the_audience do |dialog|
      expect(dialog).to have_field(form_text("visibility.specific_people"), disabled: true)
      expect(dialog).to have_text(form_text("no_people"))
      invite = dialog.find_link(form_text("invite_someone"))
      expect(invite["href"]).to end_with(new_workspace_invitation_path(community))
      expect(invite["target"]).to eq("_blank")
      expect_aaa_in_both_themes
    end
  end

  it "says why specific people can't be picked to someone who may not invite" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    in_the_audience do |dialog|
      expect(dialog).to have_field(form_text("visibility.specific_people"), disabled: true)
      expect(dialog).to have_text(form_text("no_people"))
      expect(dialog).to have_no_link(form_text("invite_someone"))
    end
  end

  it "keeps the choice on a memory already shared with people who have all left" do
    community = lakeside
    author = member_in(community)
    friend = person_in(community, "Ben", "Lund")
    memory = community_memory(community, author, visibility: "specific_people", person_ids: [ friend.id ])
    community.memberships.find_by!(user: friend).leave!
    sign_in_via_form(author)

    visit edit_workspace_memory_path(community, memory)

    in_the_audience { |dialog| expect(dialog).to have_checked_field(form_text("visibility.specific_people")) }
  end

  it "counts the people once there are too many to name" do
    community = lakeside
    author = member_in(community)
    people = %w[Ada Ben Cleo Dov].map { |first| person_in(community, first, "Lund") }
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    choose_audience("specific_people") { |dialog| people.each { |person| dialog.check person.full_name } }

    expect(bar).to have_text(line("people_counted", number: 4))
    expect(page).to have_button(line("save_people_counted", number: 4))
  end

  it "offers a content warning and who may reply once the memory is to be shared" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    in_form_row("more") do |dialog|
      expect(dialog).to have_no_text(form_text("viewers_heading"))
      expect(dialog).to have_text(form_text("viewers_later"))
    end
    choose_audience "community"

    in_form_row("more") do |dialog|
      expect(dialog).to have_text(form_text("viewers_heading"))
      expect(dialog).to have_no_text(form_text("viewers_later"))
    end
  end

  it "keeps a warning already written in reach on a private memory" do
    community = lakeside
    author = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Words." } ], content_warning: "Grief").tap(&:save!)
    sign_in_via_form(author)

    visit edit_workspace_memory_path(community, memory)

    expect(form_row("more")).to have_text(form_text("row_answers.warning"))
    in_form_row("more") { |dialog| expect(dialog).to have_field(form_text("warning_label"), with: "Grief") }
  end

  it "says that someone the author named sees it too, and only saves changes while the audience stays" do
    community = lakeside
    author = member_in(community)
    friend = person_in(community, "Ben", "Lund")
    named = person_in(community, "Cleo", "Park")
    memory = community_memory(community, author, visibility: "specific_people", person_ids: [ friend.id ])
    memory.resources.first.mention(by: author, person: named)
    sign_in_via_form(author)

    visit edit_workspace_memory_path(community, memory)
    expect(bar).to have_text("You and Ben Lund will see this, and so will Cleo Park, because you named them")
    expect(page).to have_button(line("save_changes"))
    choose_audience "only_me"

    expect(bar).to have_text(line("only_me"))
    expect(page).to have_button(line("save_only_me"))
  end

  it "leads from the refusal to the choices when there is no one to share with" do
    community = lakeside
    author = member_in(community)
    person_in(community, "Ben", "Lund")
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "The dinner after."
    choose_audience "specific_people"

    click_button line("save_nobody_yet"), exact: true

    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(bar).to have_css("[data-faults]")
    expect(page).to have_button(line("save_nobody_yet"), exact: true)
    find("[data-slot='error-summary'] a").click
    dialog = opened_form_dialog("memory-audience")
    expect(dialog).to have_field("Ben Lund", type: "checkbox")
    expect(dialog).to have_field(I18n.t("workspaces.memories.people_filter.label"))
  end

  it "keeps who will see it beside the save button wherever the page is scrolled to, with a way to change it" do
    community = lakeside
    sign_in_via_form(member_in(community))
    in_view = "document.querySelector('[data-save-bar]').getBoundingClientRect().bottom <= innerHeight"

    [ [ 1440, 700 ], [ 800, 700 ], [ 390, 844 ] ].each do |width, height|
      with_viewport(width, height) do
        visit new_workspace_memory_path(community)
        page.scroll_to(:top)
        expect(page).to have_no_css("[data-community-tabs]")
        expect(page.evaluate_script(in_view)).to be(true)
        expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
        within("[data-save-bar]") do
          expect(page).to have_text(line("only_me"))
          expect(page).to have_button(line("save_only_me"))
          click_button form_text("change")
        end

        expect(page).to have_css("#memory-audience[open] #memory_visibility_only_me:focus")
        expect(page.evaluate_script("innerHeight - document.querySelector('#memory-audience [data-modal-target=panel]').getBoundingClientRect().bottom < 1")).to be(true) if width == 390
        choose form_text("visibility.community")
        expect(find("[data-save-bar]")).to have_text(line("community"))
        click_button form_text("done")
        expect(page).to have_css("[data-save-bar] button[aria-haspopup=dialog]:focus")
      end
    end
    expect_aaa_in_both_themes
  end

  it "keeps the audience readable beside every button, and what the keyboard is on clear of them" do
    community = lakeside
    sign_in_via_form(member_in(community))
    covered = <<~JS
      (() => {
        const on = document.activeElement, bar = document.querySelector("[data-save-bar]")
        if (!on.closest("#memory-draft-form") || bar.contains(on) || on.isContentEditable) return null
        const box = on.getBoundingClientRect(), foot = bar.getBoundingClientRect()
        return box.bottom > foot.top + 1 && box.top < foot.bottom ? on.outerHTML.slice(0, 120) : null
      })()
    JS

    [ [ 320, 640 ], [ 640, 700 ], [ 768, 700 ], [ 1024, 700 ] ].each do |width, height|
      with_viewport(width, height) do
        visit new_workspace_memory_path(community)
        choose_audience "community"

        lines = page.evaluate_script("(({ offsetHeight }) => offsetHeight / 24)(document.querySelector('[data-memory-audience-target=line]'))")
        expect(lines).to be <= 2.5, "#{lines} lines at #{width}"
        page.execute_script("document.querySelector('#memory_title').focus()")
        hidden = Array.new(30) { page.send_keys(:tab) && page.evaluate_script(covered) }.compact
        expect(hidden).to be_empty, "#{hidden.first} at #{width}"
      end
    end
  end

  it "takes the first press of the save button on a phone, where the button stays in view" do
    community = lakeside
    sign_in_via_form(member_in(community))

    with_viewport(390, 844) do
      visit new_workspace_memory_path(community)
      click_button I18n.t("cookie_consent.reject_non_essential")
      expect(page).to have_no_button(I18n.t("cookie_consent.reject_non_essential"))
      click_button line("save_only_me")

      expect(page).to have_css("[data-slot='error-summary']")
    end
  end

  it "sets the details beside the writing where there is room, and below it on a phone" do
    community = lakeside
    sign_in_via_form(member_in(community))
    left_edge = ->(id) { page.evaluate_script("document.getElementById('#{id}').getBoundingClientRect().left") }

    with_viewport(1440, 900) do
      visit new_workspace_memory_path(community)
      expect(left_edge.call("memory-details-heading")).to be > left_edge.call("memory_title") + 300
    end
    with_viewport(390, 844) do
      visit new_workspace_memory_path(community)
      expect(left_edge.call("memory-details-heading")).to be < 60
      expect(page.evaluate_script("document.documentElement.scrollWidth")).to be <= 390
    end
  end
end
