require "rails_helper"

# The dialog of a person's own photos on a memory's form and a reflection's. See /docs/developer/screens.
RSpec.describe "Choosing from Your photos", :photos, type: :system, community_members: true, taking_part: true do
  def own_photo(community, by:, **) = photo_on(community_memory(community, by), by: by, **).owned_photo

  def ask_for_yours
    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.own")).click
  end

  def choose_from_yours
    ask_for_yours
    expect(page).to have_css("#photo-chooser [data-photo-chooser-target='choice']")
  end

  def chooser_text(key, count: nil) = I18n.t("photos.choices.script.#{key}").sub("%{count}", count.to_s)

  def previews = all("[data-photo-preview] img").map { |image| image[:src][%r{/photos/\d+.*}] }

  it "adds those ticked to a new memory, described as they are, and changes their words everywhere" do
    community = lakeside
    me = member_in(community)
    boats = own_photo(community, by: me, alt_text: "Boats at the start", taken_on: "1998-05")
    dock = own_photo(community, by: me, alt_text: "The dock")
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)

    choose_from_yours
    expect(page).to have_button(chooser_text("add_none"), disabled: true)
    check "Boats at the start", allow_label_click: true
    check "The dock", allow_label_click: true
    expect(page).to have_css("#photo-chooser [role='status']", text: chooser_text("chosen_other", count: 2))
    click_button chooser_text("add_other", count: 2)

    expect(page).to have_no_css("dialog[open]")
    expect(page).to have_css("[data-memory-form-target='picked']", text: form_text("photos_picked.added_other", count: 2))
    expect(previews).to eq([ photo_path(boats, size: "small"), photo_path(dock, size: "small") ])
    expect(photos_on_the_form).to eq([ "Boats at the start", "The dock" ])

    click_button step_text("change", number: 1, description: "Boats at the start")
    expect(page).to have_text(form_text("photo_shared"))
    expect(find_field(form_text("alt_label"))["aria-describedby"].split.map { |id| find("##{id}", visible: :all).text(:all) }).to include(form_text("photo_shared"))
    fill_in form_text("alt_label"), with: "Eight boats"
    click_button step_text("done")
    choose_audience("community")
    find("[data-save-bar] [type=submit]", match: :first).click

    expect(page).to have_css("img[alt='Eight boats']")
    expect(boats.parts.reload.map(&:alt_text)).to eq([ "Eight boats" ] * 2)
    expect(boats.reload.taken_on).to eq("1998-05")
  end

  it "starts a chosen photo as it was last framed, with all of it there to frame again" do
    community = lakeside
    me = member_in(community)
    boats = own_photo(community, by: me, alt_text: "Boats at the start")
    boats.update!(framing: "90 0 0 10000 5000")
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)

    choose_from_yours
    check "Boats at the start", allow_label_click: true
    click_button chooser_text("add_one", count: 1)

    expect(page).to have_no_css("dialog[open]")
    framing = find("[data-memory-new-photo] [data-photo-framing]", visible: :all)
    expect(framing.value).to eq("90 0 0 10000 5000")
    expect(framing["data-drawn"]).to eq("90 0 0 10000 5000")
    expect(framing["data-whole"]).to eq(photo_path(boats, size: "small", whole: true))
  end

  it "marks what is here already, and brings back one just removed instead of adding it again" do
    community = lakeside
    me = member_in(community)
    boats = own_photo(community, by: me, alt_text: "Boats at the start")
    memory = boats.parts.sole.memory
    sign_in_via_form(me)
    visit edit_workspace_memory_path(community, memory)

    choose_from_yours
    expect(page).to have_field("Boats at the start", type: "checkbox", disabled: true, checked: true)
    expect(page).to have_css("#photo-chooser", text: I18n.t("photos.choices.here"))
    click_button I18n.t("photos.choices.cancel")
    expect(page).to have_no_css("dialog[open]")

    from_the_menu_of(1, "remove_one")
    choose_from_yours
    check "Boats at the start", allow_label_click: true
    click_button chooser_text("add_one", count: 1)

    expect(page).to have_no_css("dialog[open]")
    expect(photos_on_the_form).to eq([ "Boats at the start" ])
    expect(page).to have_no_button(undo_removing)
  end

  it "keeps the ticks of one page while on another, and leaves the focus where it was" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, me)
    25.times { |number| photo_on(memory, by: me, alt_text: "Boat #{number}") }
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)

    choose_from_yours
    check "Boat 24", allow_label_click: true
    within("#photo-chooser") { click_link "2" }
    expect(page).to have_field("Boat 0", type: "checkbox")
    expect(page).to have_css("ul[aria-label='#{I18n.t("photos.choices.page", number: 2, total: 2)}']:focus")
    check "Boat 0", allow_label_click: true
    within("#photo-chooser") { click_link "1" }
    expect(page).to have_field("Boat 24", type: "checkbox", checked: true)
    click_button chooser_text("add_other", count: 2)

    expect(page).to have_css("[data-memory-new-photo]", count: 2)
    expect(page).to have_button(form_text("add.button"), focused: true)
  end

  it "is in the menu of things to add, for whoever has added a photo before" do
    community = lakeside
    me = member_in(community)
    own_photo(community, by: me, alt_text: "Boats at the start")
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)
    click_button form_text("add.button")

    expect(all("[role='menuitem'] [data-add-name]").map(&:text)).to eq(%w[photos own link].map { |kind| form_text("add.#{kind}") })
    expect_aaa_in_both_themes
  end

  it "stays as it is while the page behind redraws itself" do
    community = lakeside
    me = member_in(community)
    own_photo(community, by: me, alt_text: "Boats at the start")
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)
    choose_from_yours
    check "Boats at the start", allow_label_click: true

    page.execute_script("document.addEventListener('turbo:render', () => { document.body.dataset.refreshed = 'yes' }, { once: true }); Turbo.session.refresh(location.href)")
    expect(page).to have_css("body[data-refreshed='yes']")
    click_button chooser_text("add_one", count: 1)

    expect(page).to have_css("[data-memory-new-photo]", count: 1)
  end

  it "says when the photos can't be fetched, and fetches them when asked again" do
    community = lakeside
    me = member_in(community)
    own_photo(community, by: me, alt_text: "Boats at the start")
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script("const send = window.fetch; window.fetch = (...sent) => { window.fetch = send; return Promise.reject(new TypeError('offline')) }")

    ask_for_yours
    expect(page).to have_css("#photo-chooser [role='alert']", text: I18n.t("photos.choices.lost"))
    expect(page).to have_no_text(I18n.t("photos.choices.loading"))
    click_button I18n.t("photos.choices.ask_again")

    expect(page).to have_field("Boats at the start", type: "checkbox")
    expect(page).to have_no_text(I18n.t("photos.choices.lost"))
    expect(page).to have_css("#photo-chooser [role='status']", text: I18n.t("photos.choices.offered", count: 1))
  end

  it "fits a phone" do
    community = lakeside
    me = member_in(community)
    own_photo(community, by: me, alt_text: "Boats at the start", taken_on: "1998-05")
    cdp_resize(390, 844)
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)

    choose_from_yours
    check "Boats at the start", allow_label_click: true

    expect(page).to have_button(chooser_text("add_one", count: 1))
    expect(page.evaluate_script("document.querySelector('#photo-chooser').scrollWidth <= window.innerWidth")).to be(true)
  end

  it "adds one to a reflection" do
    community = lakeside
    me = member_in(community)
    boats = own_photo(community, by: me, alt_text: "Boats at the start")
    memory = community_memory(community, member_in(community))
    sign_in_via_form(me)
    visit new_workspace_memory_reflection_path(community, memory)

    write_words(I18n.t("workspaces.memories.reflections.form.words_label"), with: "I was there too")
    choose_from_yours
    check "Boats at the start", allow_label_click: true
    click_button chooser_text("add_one", count: 1)
    expect(page).to have_css("[data-memory-new-photo]", count: 1)
    click_button I18n.t("workspaces.memories.reflections.form.save")

    expect(page).to have_css("img[alt='Boats at the start']")
    expect(boats.parts.reload.map(&:memory)).to include(memory)
  end

  it "adds more than a form can upload at once" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, me)
    11.times { |number| photo_on(memory, by: me, alt_text: "Boat #{number}") }
    sign_in_via_form(me)
    visit new_workspace_memory_path(community)

    choose_from_yours
    all("[data-photo-chooser-target='choice']", count: 11).each { |box| box.find(:xpath, "ancestor::label").click }
    click_button chooser_text("add_other", count: 11)

    expect(page).to have_css("[data-memory-new-photo]", count: 11)
    find("[data-save-bar] [type=submit]", match: :first).click
    expect(page).to have_css("h1")
    expect(page).to have_no_css("#memory-draft-form")
    expect(Memory.where(author: me).order(:id).last.resources.count).to eq(11)
  end
end
