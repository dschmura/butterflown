require "rails_helper"

RSpec.describe "Linking memories", type: :system, community_members: true, taking_part: true do
  it "writes a memory that follows from another, and finds each from the other" do
    community = lakeside
    upstream_author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    upstream = community_memory(community, upstream_author, body: "The spring regatta, in the rain.")

    writer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
    sign_in_via_form(writer)
    visit workspace_memory_path(community, upstream)

    click_link I18n.t("workspaces.memories.actions.follow")
    expect(form_row("more")).to have_text("Follows “The spring regatta, in the rain.” – Ana Ruiz")
    in_form_row("more") { |dialog| expect(dialog.find_field(I18n.t("workspaces.memories.form.follows.label")).value).to eq(upstream.id.to_s) }
    write_words I18n.t("workspaces.memories.form.words_label"), with: "The dinner after, when we finally dried off."
    choose_audience "community"
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.form.audience_line.save_community")

    within("[data-follows-from]") { find("a", text: "Follows from the memory by Ana Ruiz").click }
    within("[data-related-memories]") { expect(page).to have_text("The dinner after") }
    expect_aaa_in_both_themes
  end

  it "asks before taking a link off, and lands on the list, or on the memory once the list is empty" do
    community = lakeside
    upstream_author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    upstream = community_memory(community, upstream_author, body: "The spring regatta, in the rain.")

    following_memory(community, by: member_in(community), to: upstream, body: "The dinner after.")
    following_memory(community, by: member_in(community), to: upstream, body: "The bus home.")
    sign_in_via_form(upstream_author)
    visit workspace_memory_path(community, upstream)

    first_remove = all("[data-remove-link]").first
    first_remove.find("summary").click
    expect(first_remove).to have_text(I18n.t("workspaces.memories.show.remove_link_question", credit: "").split("’s").last.strip)
    expect_aaa_in_both_themes
    first_remove.click_button(I18n.t("workspaces.memories.form.cancel"))
    expect(page).to have_css("[data-remove-link] summary:focus")

    2.times do |n|
      remove = first("[data-remove-link]")
      remove.find("summary").click
      remove.click_button(I18n.t("workspaces.memories.show.remove_link_confirm"))
      expect(page).to have_css("#toast-pills[aria-live='polite']", text: I18n.t("workspaces.memories.links.destroy.removed"), visible: :all)
      expect(page).to have_css(n.zero? ? "#related-heading:focus" : "#memory-heading:focus")
    end
    expect(page).to have_no_css("[data-related-memories]")
  end

  it "never lets the phone's save bar cover the field being written in" do
    community = lakeside

    sign_in_via_form(member_in(community))
    with_viewport(390, 844) do
      visit new_workspace_memory_path(community)

      words_editor(I18n.t("workspaces.memories.form.words_label")).find("[contenteditable='true']").click

      expect(page.evaluate_script("getComputedStyle(document.querySelector('form [class*=\"sticky\"]')).position")).to eq("static")
    end
  end
end
