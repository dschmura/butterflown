# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Tag group component", type: :system do
  def remove(name) = I18n.t!("modelrails_ui.tag_group.remove", label: name)
  def removed(name) = I18n.t!("modelrails_ui.tag_group.removed", label: name)

  def tags = page.all("li", minimum: 0).map(&:text)
  def sent = page.all("input[name='article[reviewer_ids][]']", visible: :all).map(&:value)
  def focused = cdp_evaluate("document.activeElement.ariaLabel ?? document.activeElement.role")

  def expect_removed(name)
    expect(page).to have_no_css("li", exact_text: name)
    expect(page).to have_css("[role='status']", exact_text: removed(name))
  end

  %w[default with_links with_nothing_chosen].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/tag_group_component/#{scenario}"

      expect(page).to have_css("[role='group'][aria-labelledby]")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  %w[Enter Space].each do |key|
    it "removes a tag with #{key}, says so, and moves to the next one" do
      visit "/rails/view_components/ui/tag_group_component/default"
      tab_until_focused("button[aria-label='#{remove("Ada")}']")

      cdp_press(key)

      expect_removed("Ada")
      expect(tags).to eq(%w[Grace Katherine])
      expect(sent).to eq([ "", "2", "3" ])
      expect(focused).to eq(remove("Grace"))
    end
  end

  it "moves to the tag before when the last one in the row goes" do
    visit "/rails/view_components/ui/tag_group_component/default"
    tab_until_focused("button[aria-label='#{remove("Katherine")}']")

    cdp_press("Enter")

    expect_removed("Katherine")
    expect(focused).to eq(remove("Grace"))
  end

  it "moves to the group and says there are none when every tag is gone" do
    visit "/rails/view_components/ui/tag_group_component/default"
    tab_until_focused("button[aria-label='#{remove("Ada")}']")

    3.times { cdp_press("Enter") }

    expect_removed("Katherine")
    expect(page).to have_text(I18n.t!("modelrails_ui.tag_group.empty"))
    expect(focused).to eq("group")
    expect(sent).to eq([ "" ])
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  # Focus is on the next button while the key is still down.
  it "removes one tag when Enter is held" do
    visit "/rails/view_components/ui/tag_group_component/default"
    tab_until_focused("button[aria-label='#{remove("Ada")}']")

    enter = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 }
    [ false, true, true ].each { |repeat| cdp_command("Input.dispatchKeyEvent", type: "keyDown", text: "\r", autoRepeat: repeat, **enter) }
    cdp_command("Input.dispatchKeyEvent", type: "keyUp", **enter)

    expect_removed("Ada")
    expect(tags).to eq(%w[Grace Katherine])
  end

  it "tells the page about each removal, once the tag is gone from the form" do
    visit "/rails/view_components/ui/tag_group_component/default"
    page.execute_script(<<~JS)
      window.heard = []
      const sent = () => [...document.querySelectorAll("[role=group] input")].map(({ value }) => value).join()
      document.addEventListener("change", () => window.heard.push(["change", sent()]))
      document.addEventListener("tag-group:removed", ({ detail }) => window.heard.push(["removed", detail.label]))
    JS

    click_button remove("Grace")

    expect_removed("Grace")
    expect(page.evaluate_script("window.heard")).to eq([ [ "change", ",1,3" ], [ "removed", "Grace" ] ])
  end

  it "keeps a removed tag away, and focus in place, when the page refreshes itself" do
    visit "/rails/view_components/ui/tag_group_component/default"
    tab_until_focused("button[aria-label='#{remove("Ada")}']")
    cdp_press("Enter")
    expect_removed("Ada")

    refresh_this_page

    expect(tags).to eq(%w[Grace Katherine])
    expect(focused).to eq(remove("Grace"))
  end
end
