require "rails_helper"

RSpec.describe "The identity picker's color for someone who never chose one", type: :system do
  def purple = "rgb(88, 28, 135)"

  def open_workspace_picker(primary_color:)
    owner = create(:user)
    workspace = create(:workspace, primary_color: primary_color)
    create(:membership, :owner, user: owner, workspace: workspace)
    sign_in_via_cookie(owner)
    visit edit_workspace_path(workspace)
    open_picker_under_a_purple_brand
  end

  def open_avatar_picker
    sign_in_via_cookie(create(:user, primary_color: nil))
    visit edit_settings_profile_path
    open_picker_under_a_purple_brand
  end

  def open_picker_under_a_purple_brand
    page.execute_script("document.documentElement.style.setProperty('--primary-900', '#{purple}')")
    open_identity_picker
    select_identity_source("Initials")
    expect_color_picker_visible
  end

  def disc_colors
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("#identity-picker-hub .bg-hue-initials"), (disc) => getComputedStyle(disc).backgroundColor)
    JS
  end

  def interactive_color_on_main
    page.evaluate_script("getComputedStyle(document.querySelector('main')).getPropertyValue('--color-interactive').trim()")
  end

  def color_name = find("[data-identity-picker-target='colorHex']").text

  def slider = find("[data-identity-picker-target~='colorSlider']")

  it "previews the brand color a workspace shows, and names it the default" do
    open_workspace_picker(primary_color: nil)

    expect(interactive_color_on_main).to eq(purple)
    expect(disc_colors).to eq([ purple, purple ])
    expect(slider).to match_css("[data-hue-default]")
    expect(color_name).to eq(I18n.t("identity_picker.default_color_name"))
  end

  it "previews the brand color for an avatar too" do
    open_avatar_picker

    expect(disc_colors).to eq([ purple, purple ])
    expect(color_name).to eq(I18n.t("identity_picker.default_color_name"))
  end

  it "previews a picked hue, and the default again at the hue that saves as no choice" do
    open_workspace_picker(primary_color: nil)

    set_identity_color_hue(120)

    expect(disc_colors.uniq).to contain_exactly(a_string_matching(/\Aoklch\(.* 120\)\z/))
    expect(slider).to match_css(":not([data-hue-default])")
    expect(color_name).to eq("Green")

    set_identity_color_hue(Identity::DEFAULT_HUE)

    expect(disc_colors).to eq([ purple, purple ])
    expect(slider).to match_css("[data-hue-default]")
    expect(color_name).to eq(I18n.t("identity_picker.default_color_name"))
  end

  it "opens on the chosen hue and its name" do
    open_workspace_picker(primary_color: 300)

    expect(disc_colors.uniq).to contain_exactly(a_string_matching(/\Aoklch\(.* 300\)\z/))
    expect(color_name).to eq("Purple")
  end

  it "passes axe AAA in both themes on the default color" do
    open_workspace_picker(primary_color: nil)

    expect_aaa_in_both_themes
  end
end
