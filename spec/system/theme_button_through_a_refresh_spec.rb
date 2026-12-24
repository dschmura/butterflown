require "rails_helper"

RSpec.describe "The theme button when the page refreshes itself", type: :system do
  def expect_the_button_to_show(theme)
    within("body > header") do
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
      open_subscribed_page workspace_path(workspace)
      expect_the_button_to_show(theme)

      refresh_open_pages_of(workspace)

      expect_the_button_to_show(theme)
      expect_the_phone_menu_button_to_show(theme)
    end
  end

  it "shows a theme chosen on the open page, and the next press moves on from it" do
    workspace = create(:workspace, name: "Harbor")
    sign_in_new_owner_of(workspace)
    open_subscribed_page workspace_path(workspace)
    click_button I18n.t("theme.system"), exact: true
    expect_the_button_to_show("light")

    refresh_open_pages_of(workspace)

    expect_the_button_to_show("light")
    click_button I18n.t("theme.light"), exact: true
    expect_the_button_to_show("dark")
  end
end
