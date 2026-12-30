require "rails_helper"

# Adding and taking off tags without leaving the memory. /docs/developer/tags
RSpec.describe "Tagging without leaving the memory", :photos, type: :system, community_members: true, taking_part: true do
  def box_text(key, **) = I18n.t("workspaces.memories.tags.box.#{key}", **)

  def open_tags = click_link(I18n.t("workspaces.memories.side.#{page.has_css?("[data-memory-side] [data-memory-tags]", wait: 0) ? "change_tags" : "add_tag"}"))

  def open_part_tags = click_link(I18n.t("workspaces.memories.actions.tag"))

  def tag_field = find_field(box_text("label"))

  def refresh_the_page
    page.execute_script("document.addEventListener('turbo:render', () => { document.body.dataset.refreshed = 'yes' }, { once: true }); Turbo.session.refresh(location.href)")
    expect(page).to have_css("body[data-refreshed='yes']")
    page.execute_script("delete document.body.dataset.refreshed")
  end

  it "adds one of the community's tags by picking it, then a new one with Enter, and puts the box away" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author, body: "The spring regatta, in the rain.")
    community_memory(community, author).tag_with("Spring Musical", by: author)
    sign_in_via_form(member_in(community))
    visit workspace_memory_path(community, memory)

    open_tags
    expect(page).to have_field(box_text("label"), focused: true)
    done, all_tags = [ box_text("done"), box_text("all") ].map { |words| find_link(words).rect }
    expect(all_tags["x"] - (done["x"] + done["width"])).to be > 40
    tag_field.send_keys("spr")
    expect_aaa_in_both_themes
    find("[role=option]", text: "Spring Musical").click
    expect(page).to have_css("[data-tag-name]", text: "Spring Musical")
    expect(page).to have_css("[role=status]", text: I18n.t("workspaces.memories.tags.create.added", name: "Spring Musical"), visible: :all)
    expect(page).to have_field(box_text("label"), with: "", focused: true)
    tag_field.send_keys("Boathouse", :enter)
    expect(page).to have_css("[data-tag-name]", text: "Boathouse")
    expect_aaa_in_both_themes
    click_link box_text("done")

    expect(page).to have_css("[data-memory-tags] a", count: 2)
    expect(page).to have_link(I18n.t("workspaces.memories.side.change_tags"), focused: true)
    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(memory.tags.reload.map(&:name)).to contain_exactly("Boathouse", "Spring Musical")
  end

  it "takes several words typed one after another, without waiting" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)

    open_tags
    tag_field.send_keys("Boathouse", :enter, :enter, "Jones Hall")
    expect(page).to have_css("[data-tag-name]", text: "Boathouse")
    expect(page).to have_field(box_text("label"), with: "Jones Hall", focused: true)
    expect(page).to have_no_css("[aria-invalid=true]")
    tag_field.send_keys(:enter)

    expect(page).to have_css("[data-tag-name]", text: "Jones Hall")
    expect(memory.tags.reload.map(&:name)).to contain_exactly("Boathouse", "Jones Hall")
  end

  it "adds a word still in the field when Done is pressed" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)

    open_tags
    tag_field.send_keys("Boathouse")
    click_link box_text("done")

    expect(page).to have_css("[data-memory-tags] a", text: "Boathouse")
    expect(page).to have_no_field(box_text("label"))
    expect(memory.tags.reload.map(&:name)).to eq([ "Boathouse" ])
  end

  it "says what is wrong beside the field, and takes a tag off" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.tag_with("Boathouse", by: author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)

    open_tags
    tag_field.send_keys("boathouse", :enter)
    expect(page).to have_text(I18n.t("activerecord.errors.models.tagging.attributes.tag_id.taken"))
    expect(tag_field["aria-invalid"]).to eq("true")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.tags.box.remove", name: "Boathouse", item: I18n.t("workspaces.memories.tags.target.this_memory"))

    expect(page).to have_no_css("[data-tag-name]")
    expect(page).to have_field(box_text("label"), focused: true)
    expect(memory.tags.reload).to be_empty
  end

  it "tags one photo in the open viewer, where the arrow keys and Escape belong to the field" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    photos = [ "The pier", "The dock" ].map { |description| photo_on(memory, by: author, alt_text: description) }
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)
    click_button I18n.t("workspaces.memories.photo_viewer.open", number: 2, total: 2, description: "The dock"), exact: true

    within("dialog[open]") do
      open_part_tags
      tag_field.send_keys("Jones", :left, :right, " Hall", :enter)
      expect(page).to have_css("[data-tag-name]", text: "Jones Hall")
      expect(page).to have_css("img[alt='The dock']")
    end
    expect_aaa_in_both_themes
    tag_field.send_keys(:escape)

    within("dialog[open]") { expect(page).to have_css("[data-memory-tags] a", text: "Jones Hall") }
    expect(photos.map { |photo| photo.tags.reload.map(&:name) }).to eq([ [], [ "Jones Hall" ] ])
  end

  it "tags a reflection where it stands" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    ben = member_in(community)
    reflection = memory.add_reflection(by: ben, body: "I was in the second boat.")
    sign_in_via_form(ben)
    visit workspace_memory_path(community, memory)

    within("[data-reflection='#{reflection.id}']") do
      open_part_tags
      tag_field.send_keys("Boathouse", :enter)
      expect(page).to have_css("[data-tag-name]", text: "Boathouse")
    end

    expect(reflection.tags.reload.map(&:name)).to eq([ "Boathouse" ])
    expect(memory.tags.reload).to be_empty
  end

  it "keeps the box and a half-written comment when the page refreshes itself" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)
    write_comment(I18n.t("workspaces.memories.comments.form.label"), with: "I remember")

    open_tags
    tag_field.send_keys("Boathouse", :enter)
    expect(page).to have_css("[data-tag-name]", text: "Boathouse")
    tag_field.send_keys("Jon")
    refresh_the_page

    expect(page).to have_field(box_text("label"), with: "Jon")
    expect(page).to have_css("#comment-on-memory-body", text: "I remember")
  end

  it "fits a phone, and leads to every tag on its own page" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.tag_with("The last night of the spring musical, before the storm came", by: author)
    sign_in_via_form(author)

    with_viewport(320, 700) do
      visit workspace_memory_path(community, memory)
      open_tags
      expect(page).to have_field(box_text("label"), focused: true)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      click_link box_text("all")

      expect(page).to have_css("h1", text: I18n.t("workspaces.memories.tags.index.heading"))
    end
  end

  it "shows the memory as it is now when the tag to take off has gone already" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    memory.tag_with("Boathouse", by: author)
    sign_in_via_form(author)
    visit workspace_memory_path(community, memory)
    open_tags
    expect(page).to have_css("[data-tag-name]", text: "Boathouse")
    Tagging.destroy_all

    click_button I18n.t("workspaces.memories.tags.box.remove", name: "Boathouse", item: I18n.t("workspaces.memories.tags.target.this_memory"))

    expect(page).to have_no_css("[data-tag-name]")
    expect(page).to have_css("#memory-heading")
  end
end
