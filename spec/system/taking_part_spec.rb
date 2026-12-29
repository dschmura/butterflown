require "rails_helper"

RSpec.describe "Taking part in a memory", :photos, type: :system, community_members: true, taking_part: true do
  def actions(key) = I18n.t("workspaces.memories.actions.#{key}")

  # Width and height of the element a selector finds, as the browser lays it out.
  def size_of(selector) = page.evaluate_script("(() => { const r = document.querySelector(#{selector.to_json}).getBoundingClientRect(); return [Math.round(r.width), Math.round(r.height)] })()")

  it "reflects with words and a photo, then comments on the reflection, from the memory page" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    writer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
    sign_in_via_form(writer)
    visit workspace_memory_path(community, memory)

    click_link actions("reflect")
    write_words I18n.t("workspaces.memories.reflections.form.words_label"), with: "I steered, badly."
    pick_photos jpeg_tempfile
    describe_photo(1, "The cox's seat, empty")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.reflections.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.reflections.create.saved"))
    within("[data-reflection]") do
      expect(page).to have_text("Ben Okafor")
      expect(page).to have_css("img[alt=\"The cox's seat, empty\"]")
      write_comment I18n.t("workspaces.memories.comments.form.label_on_reflection", credit: "Ben Okafor"), with: "I remember the splash."
      click_button I18n.t("workspaces.memories.comments.form.post")
    end
    expect(page).to have_text(I18n.t("workspaces.memories.comments.create.posted"))
    expect(page).to have_text("I remember the splash.")
    # Where the page was left, a link stands half under the header and is measured as small.
    page.scroll_to(:top)
    expect_aaa_in_both_themes
  end

  it "keeps the quiet actions under More, at 44px, and hides a reflection at once with Undo first in the page" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    reflection = memory.add_reflection(by: member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park")), body: "Not for me.")
    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)

    row = "[data-actions='reflection-#{reflection.id}']"
    find("#{row} summary").click
    expect(page).to have_text(actions("flag_hint"))
    expect(size_of("#{row} summary")).to all(be >= 44)
    expect(size_of("#{row} form button")).to all(be >= 44)
    # The row's pull to the left stays inside its card, so no focus ring is cut off.
    inside = page.evaluate_script("document.querySelector(#{row.to_json}).getBoundingClientRect().left >= " \
                                  "document.querySelector('[data-reflection]').getBoundingClientRect().left")
    expect(inside).to be(true)
    find("#{row} summary").send_keys(:escape)
    expect(page).to have_css("#{row} details:not([open])", visible: :all)
    expect(page).to have_css("#{row} summary:focus")

    find("#{row} summary").click
    within(row) { click_button actions("hide_reflection") }

    expect(page).to have_no_text("Not for me.")
    notice = find("[data-undo-notice]")
    expect(page.evaluate_script("document.querySelector('main').contains(document.querySelector('[data-undo-notice]')) && document.querySelector('[data-undo-notice]') === document.querySelector('main [data-undo-notice]')")).to be(true)
    expect(notice).to have_css("[role='status']")
    expect(page).to have_css("[data-undo-notice] button:focus", text: I18n.t("toasts.undo"))
    expect(size_of("[data-undo-notice] form button")).to all(be >= 44)
    within(notice) { click_button I18n.t("toasts.undo") }
    expect(page).to have_text("Not for me.")
  end

  it "moves focus into the composer from its Comment link" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)

    within("[data-actions='memory-#{memory.id}']") { click_link actions("comment") }

    expect(page).to have_css("#comment-on-memory-body:focus-within")
  end

  it "asks before hiding a whole memory, and brings it back from My Butterflown" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)

    within("[data-actions='memory-#{memory.id}']") do
      find("summary", text: actions("more")).click
      click_link actions("hide_memory")
    end
    expect(page).to have_text(I18n.t("workspaces.memories.hides.new.lede"))
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.hides.new.confirm")
    find("[data-undo-notice] button[aria-label='#{I18n.t('toasts.close')}']").click
    expect(page).to have_no_css("[data-undo-notice]")
    visit home_path

    find("[data-home-section='set-aside'] summary").click
    within("[data-home-section='hidden']") { click_button I18n.t("homes.set_aside.hidden.show_again") }
    expect(page).to have_text("The regatta.")
  end

  it "asks the author to remove something, and the author answers from My Butterflown without learning who asked" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    requester = member_in(community, user: create(:user, first_name: "Dev", last_name: "Mehta"))
    sign_in_via_form(requester)
    visit workspace_memory_path(community, memory)
    within("[data-actions='memory-#{memory.id}']") do
      find("summary", text: actions("more")).click
      click_link actions("ask_to_remove")
    end
    choose I18n.t("workspaces.removal_requests.new.author")
    fill_in I18n.t("workspaces.removal_requests.new.reason"), with: "It names my brother."
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.removal_requests.new.submit")
    expect(page).to have_text(I18n.t("workspaces.removal_requests.create.sent"))

    sign_in_via_form(author)
    visit home_path
    within("[data-home-section='asked']") { click_link I18n.t("homes.needs_you.asked.answer") }
    expect(page).to have_text("It names my brother.")
    expect(page).to have_no_text("Dev Mehta")
    expect_aaa_in_both_themes
    choose I18n.t("workspaces.removal_requests.show.kept")
    fill_in I18n.t("workspaces.removal_requests.show.note"), with: "It's my family too."
    click_button I18n.t("workspaces.removal_requests.show.submit")
    expect(page).to have_text(I18n.t("workspaces.removal_requests.answers.create.kept"))
  end

  it "flags a comment for the admins with a reason" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    Comment.create!(commentable: memory, author: member_in(community), body: "Unkind words.")
    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)

    # On a wide screen with a mouse, a comment's actions appear when it is hovered or focused.
    find("[data-comment]").hover
    within("[data-comment]") do
      find("summary", text: actions("more")).click
      click_link actions("flag")
    end
    expect(page).to have_text(I18n.t("workspaces.flags.new.nothing_changes"))
    click_button I18n.t("workspaces.flags.new.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    fill_in I18n.t("workspaces.flags.new.reason"), with: "It mocks a teacher."
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.flags.new.submit")

    expect(page).to have_text(I18n.t("workspaces.flags.create.sent"))
    expect(page).to have_text("Unkind words.")
  end

  it "keeps a reflection as the writer's own once the original is gone" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    writer = member_in(community)
    memory.add_reflection(by: writer, body: "I steered, badly.")
    memory.discard!
    sign_in_via_form(writer)
    visit home_path

    within("[data-home-section='keep']") { click_link I18n.t("homes.needs_you.keep.action") }
    expect(page).to have_text(I18n.t("workspaces.memory_resources.keepings.new.ninety_days"))
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memory_resources.keepings.new.keep")

    expect(page).to have_text(I18n.t("workspaces.memory_resources.keepings.create.kept"))
    expect(page).to have_text("I steered, badly.")
  end
end
