require "rails_helper"

RSpec.describe "The edit-image cue on the profile avatar", type: :system do
  def tab_to(label)
    30.times do
      break if evaluate_script("document.activeElement?.getAttribute('aria-label')") == label

      find("body").send_keys(:tab)
    end
    expect(evaluate_script("document.activeElement?.getAttribute('aria-label')")).to eq(label)
  end

  def cue_opacity(label)
    evaluate_script(<<~JS)
      getComputedStyle(document.querySelector('button[aria-label="#{label}"] .bg-surface-overlay')).opacity
    JS
  end

  it "shows the pencil disc when a keyboard user tabs to the avatar" do
    user = create(:user, first_name: "Kay", last_name: "Board")
    sign_in_via_cookie(user)
    visit edit_settings_profile_path
    label = I18n.t("settings.avatars.edit.change_aria_label", initials: user.identity.initials)

    expect(cue_opacity(label)).to eq("0")
    tab_to(label)

    page.document.synchronize { raise Capybara::ExpectationNotMet unless cue_opacity(label) == "1" }
    expect(cue_opacity(label)).to eq("1")
  end
end
