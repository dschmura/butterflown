require "rails_helper"

# The rename is a colleague's change, which refreshes every open page in the workspace.
RSpec.describe "The theme button when the page refreshes itself", type: :system do
  def open_page_of(workspace)
    visit workspace_path(workspace)

    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all, minimum: 2)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
  end

  def refresh_open_pages_of(workspace, name:)
    workspace.update!(name: name)

    expect(page).to have_css("[id^='workspace-name-heading']", text: name, wait: 15)
    expect(page).to have_no_css("html[aria-busy=true]")
  end

  def expect_the_button_to_show(theme)
    within("header") do
      button = find_button(I18n.t("theme.#{theme}"), exact: true)
      expect(button).to have_css("svg", count: 1)
      expect(button).to have_css("svg[data-theme-toggle-target='#{theme}Icon']")
    end
  end

  def expect_the_phone_menu_button_to_show(theme)
    open_menu = I18n.t("navigation.mobile_menu.open")
    cdp_resize(375, 667)
    click_button open_menu

    expect_the_button_to_show(theme)
    expect(find_button(I18n.t("theme.#{theme}"), exact: true)).to have_text(I18n.t("theme.#{theme}"), exact: true)
  end

  %w[light dark system].each do |theme|
    it "still shows and names #{theme}, in the header and in the phone menu" do
      workspace = create(:workspace, name: "Harbor")
      owner = sign_in_new_owner_of(workspace)
      owner.preferences!.update!(theme: theme)
      open_page_of(workspace)
      expect_the_button_to_show(theme)

      refresh_open_pages_of(workspace, name: "Harbor Collective")

      expect_the_button_to_show(theme)
      expect_the_phone_menu_button_to_show(theme)
    end
  end

  it "shows a theme chosen on the open page, and the next press moves on from it" do
    workspace = create(:workspace, name: "Harbor")
    sign_in_new_owner_of(workspace)
    open_page_of(workspace)
    click_button I18n.t("theme.system"), exact: true
    expect_the_button_to_show("light")

    refresh_open_pages_of(workspace, name: "Harbor Collective")

    expect_the_button_to_show("light")
    click_button I18n.t("theme.light"), exact: true
    expect_the_button_to_show("dark")

    refresh_open_pages_of(workspace, name: "Harbor Crew")

    expect_the_button_to_show("dark")
  end
end
