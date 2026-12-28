require "rails_helper"

RSpec.describe "Tagging memories", type: :system, community_members: true, taking_part: true do
  def community_words(*names, author:, community:)
    names.each { |name| community_memory(community, author).tag_with(name, by: author) }
  end

  it "finds one of the community's tags by typing, adds it, and sees it on the memory" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author, body: "The spring regatta, in the rain.")
    ben = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    community_words("1998", "Boathouse", "Harbor Day", "Jones Hall", "Prom", "Spring Musical", "Senior Trip", "Winter Fair", author:, community:)
    sign_in_via_form(ben)
    visit workspace_memory_path(community, memory)

    click_link I18n.t("workspaces.memories.side.add_tag")
    click_link I18n.t("workspaces.memories.tags.box.all")
    expect(page).to have_css("h1", text: I18n.t("workspaces.memories.tags.index.heading"))
    fill_in I18n.t("workspaces.memories.tag_filter.label"), with: "spring"
    expect(page).to have_css("[role=status]", text: I18n.t("workspaces.memories.tag_filter.shown_one"))
    expect(page).to have_no_field("Prom", type: "radio")
    expect_aaa_in_both_themes
    choose "Spring Musical"
    click_button I18n.t("workspaces.memories.tags.index.form.submit")

    expect(page).to have_css("#tags-on-memory-heading:focus")
    expect(page).to have_text(I18n.t("workspaces.memories.tags.create.added", name: "Spring Musical"))
    within("[data-tags-on='memory']") { expect(page).to have_css("[data-tag-name]", text: "Spring Musical") }
    expect_aaa_in_both_themes

    click_link I18n.t("workspaces.memories.tags.index.back")
    expect(page).to have_css("[data-memory-tags] li", text: "Spring Musical")
  end

  it "types a new tag, shows a refusal in plain words, and takes a tag off again" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author, body: "The spring regatta, in the rain.")
    ben = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    sign_in_via_form(ben)
    visit workspace_memory_tags_path(community, memory)

    click_button I18n.t("workspaces.memories.tags.index.form.submit")
    expect(page).to have_css("[data-slot='error-summary']:focus", text: I18n.t("workspaces.memories.tags.create.choose_a_tag"))
    expect_aaa_in_both_themes

    fill_in I18n.t("workspaces.memories.tags.index.form.first_label"), with: "Jones Hall"
    click_button I18n.t("workspaces.memories.tags.index.form.submit")
    expect(page).to have_css("#tags-on-memory-heading:focus")

    within("[data-tags-on='memory']") { click_button I18n.t("workspaces.memories.tags.index.remove") }
    expect(page).to have_css("#tags-on-memory-heading:focus")
    expect(page).to have_text(I18n.t("workspaces.memories.tags.destroy.removed", name: "Jones Hall"))
    within("[data-tags-on='memory']") { expect(page).to have_text(I18n.t("workspaces.memories.tags.index.none")) }
    expect(memory.tags.reload).to be_empty
  end

  it "after choosing a word and typing one, comes back with none chosen, so sending again adds the typed one" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author, body: "The spring regatta, in the rain.")
    ben = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    community_words("1998", author:, community:)
    sign_in_via_form(ben)
    visit workspace_memory_tags_path(community, memory)

    choose "1998"
    fill_in I18n.t("workspaces.memories.tags.index.form.new_label"), with: "Boathouse"
    click_button I18n.t("workspaces.memories.tags.index.form.submit")

    expect(page).to have_css("[data-slot='error-summary']:focus", text: I18n.t("workspaces.memories.tags.create.one_at_a_time"))
    expect(page).to have_checked_field(I18n.t("workspaces.memories.tags.index.form.none"))
    expect(page).to have_field(I18n.t("workspaces.memories.tags.index.form.new_label"), with: "Boathouse")
    click_button I18n.t("workspaces.memories.tags.index.form.submit")

    expect(page).to have_css("#tags-on-memory-heading:focus")
    expect(memory.tags.reload.map(&:name)).to eq([ "Boathouse" ])
  end

  it "tags a reflection from its own actions" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author, body: "The spring regatta, in the rain.")
    ben = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    reflection = memory.add_reflection(by: ben, body: "I was in the second boat.")
    sign_in_via_form(ben)
    visit workspace_memory_path(community, memory)

    within("[data-reflection='#{reflection.id}']") do
      click_link I18n.t("workspaces.memories.actions.tag")
      click_link I18n.t("workspaces.memories.tags.box.all")
    end
    expect(page).to have_css("[data-tags-on='#{reflection.id}']")
    choose I18n.t("workspaces.memories.tags.target.reflection", credit: "Ben Okafor")
    fill_in I18n.t("workspaces.memories.tags.index.form.first_label"), with: "Boathouse"
    click_button I18n.t("workspaces.memories.tags.index.form.submit")

    expect(page).to have_css("#tags-on-#{reflection.id}-heading:focus")
    expect(reflection.tags.reload.map(&:name)).to eq([ "Boathouse" ])
  end
end
