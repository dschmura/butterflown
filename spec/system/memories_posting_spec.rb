require "rails_helper"

RSpec.describe "Posting a memory", :photos, type: :system, community_members: true do
  def photo_file(bytes = jpeg_with_location, name: "pier.jpg")
    Tempfile.create([ File.basename(name, ".*"), File.extname(name) ], binmode: true).tap { |file| file.write(bytes) && file.flush }.path
  end

  def form_text(key) = I18n.t("workspaces.memories.form.#{key}")

  it "shares words and two photos from the feed, with the warning previewed as the feed will show it" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    sign_in_via_form(author)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.prompt.share")
    expect(page).to have_checked_field(form_text("visibility.only_me"))
    expect(page).to have_no_field(form_text("people_legend"), visible: :visible)
    write_words form_text("words_label"), with: "We rowed to the island before breakfast."
    attach_file form_text("add_photo"), photo_file
    alt = find_field(form_text("alt_label"))
    expect(alt["aria-required"]).to eq("true")
    alt.fill_in(with: "Two canoes on a pebble beach")

    click_button form_text("add_another_photo")
    expect(page).to have_css("legend", text: form_text("photo_number").sub("%{number}", "2"))
    expect(page).to have_css("[aria-live='polite']", text: I18n.t("workspaces.memories.form.photo_added", number: 2), visible: :all)
    second_file = page.evaluate_script("document.activeElement.getAttribute('type')")
    expect(second_file).to eq("file")
    within(all("[data-memory-new-photo]").last) do
      attach_file form_text("add_photo"), photo_file(name: "dock.jpg")
      fill_in form_text("alt_label"), with: "The dock at dawn"
    end

    find("summary", text: form_text("details_summary")).click
    fill_in form_text("warning_label"), with: "Grief"
    expect(page).to have_text(I18n.t("workspaces.memories.content_warning", label: "Grief"))
    choose form_text("visibility.community")
    expect_aaa_in_both_themes
    click_button form_text("save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved"))
    expect(page).to have_css("h1", text: I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
    find("summary", text: I18n.t("workspaces.memories.content_warning_open", label: "Grief")).click
    expect(page).to have_css("img[alt='Two canoes on a pebble beach']")
    expect(page).to have_css("img[alt='The dock at dawn']")
  end

  it "shows the people to choose from only once sharing with specific people is chosen" do
    community = lakeside
    author = member_in(community)
    member_in(community, user: create(:user, first_name: "Odalys", last_name: "Brightwater"))
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)

    expect(page).to have_no_field("Odalys Brightwater")
    choose form_text("visibility.specific_people")
    check "Odalys Brightwater"
    choose form_text("visibility.only_me")

    expect(page).to have_no_field("Odalys Brightwater")
  end

  it "keeps everything typed when a photo is refused, and leads to it from the summary" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    write_words form_text("words_label"), with: "The night the boathouse roof leaked."
    attach_file form_text("add_photo"), photo_file(png_declaring(10_000, 10_001), name: "huge.png")
    fill_in form_text("alt_label"), with: "Rain on the boathouse floor"
    click_button form_text("save")

    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(words_editor(form_text("words_label"))).to have_css("[contenteditable]", text: "The night the boathouse roof leaked.")
    expect(page).to have_field(form_text("alt_label"), with: "Rain on the boathouse floor")
    expect(page).to have_button(form_text("add_another_photo"))
    expect(page).to have_no_field(form_text("guests_label"), visible: :visible)
    expect_aaa_in_both_themes
  end

  it "deletes on the author's word, after a dialog that starts on the safe choice" do
    community = lakeside
    author = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Soon gone." } ],
      visibility: "community").tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    trigger = find_button(I18n.t("workspaces.memories.edit.delete"))
    trigger.click
    dialog = find("dialog[open]")
    expect(dialog["role"]).to eq("alertdialog")
    expect(page.evaluate_script("document.getElementById(document.querySelector('dialog[open]').getAttribute('aria-labelledby')).textContent").strip)
      .to eq(I18n.t("workspaces.memories.edit.delete_title"))
    expect(page.text.scan(I18n.t("workspaces.memories.edit.delete_warning")).size).to eq(1)
    expect(page.evaluate_script("document.activeElement.textContent.trim()")).not_to eq(I18n.t("workspaces.memories.edit.delete"))
    expect_aaa_in_both_themes
    page.send_keys(:escape)
    expect(page).to have_no_css("dialog[open]")
    expect(page.evaluate_script("document.activeElement === document.querySelector('[data-action=\"click->modal#open\"]')")).to be(true)

    trigger.click
    within("dialog[open]") { click_button I18n.t("workspaces.memories.edit.delete") }

    expect(page).to have_text(I18n.t("workspaces.memories.destroy.deleted"))
    expect(page).to have_no_text("Soon gone.")
  end

  it "keeps the author's drafts on My Butterflown" do
    community = lakeside
    author = member_in(community)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Not ready yet." } ]).tap(&:save!)
    sign_in_via_form(author)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.mine")

    within("[data-home-section='drafts']") { expect(page).to have_text("Not ready yet.") }
  end
end
