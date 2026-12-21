require "rails_helper"

# #2565: an unchecked box posts nothing, so turning a switch off used to save nothing.
RSpec.describe "Turning a notification preference switch off", type: :system do
  def sign_in_with_preferences
    user = create(:user, password: "SecureP@ssw0rd123!")
    sign_in_via_cookie(user)
    user.preferences!.update!(timezone: "America/New_York")
    user
  end

  def switch_named(name) = find(:field, name: name, visible: :all)

  def stored_prefs(user) = user.preferences.reload.notification_preferences

  def turn_off(user, name)
    user.preferences.update!(notification_preferences: user.preferences.notification_preferences.deep_merge(
      "quiet_hours" => { "enabled" => true }
    ))
    visit edit_settings_notification_preferences_path
    find(:label, for: switch_named(name)[:id], match: :first, visible: :all).click
    expect(page).to have_css("#notifications-live",
      text: I18n.t("notifications.preferences.update.saved_announcement"), visible: :all)
  end

  def expect_off_after_reload(user, name, *path)
    expect(stored_prefs(user).dig(*path)).to eq(false)
    visit edit_settings_notification_preferences_path
    expect(switch_named(name)).not_to be_checked
  end

  (NotificationPreferences::CATEGORIES - [ NotificationPreferences::SECURITY_CATEGORY ]).each do |category|
    it "saves the #{category} type switch off" do
      user = sign_in_with_preferences
      name = "notification_preferences[notification_types][#{category}]"

      turn_off(user, name)

      expect_off_after_reload(user, name, "notification_types", category)
    end
  end

  NotificationPreferences::CHANNELS.each do |channel|
    it "saves the #{channel} delivery switch off" do
      user = sign_in_with_preferences
      name = "notification_preferences[delivery_methods][#{channel}][enabled]"

      turn_off(user, name)

      expect_off_after_reload(user, name, "delivery_methods", channel, "enabled")
    end
  end

  it "saves the quiet hours switch off" do
    user = sign_in_with_preferences
    name = "notification_preferences[quiet_hours][enabled]"

    turn_off(user, name)

    expect_off_after_reload(user, name, "quiet_hours", "enabled")
  end

  it "hides the urgent switch again after quiet hours are turned off and the page reloads" do
    user = sign_in_with_preferences
    turn_off(user, "notification_preferences[quiet_hours][enabled]")

    visit edit_settings_notification_preferences_path

    expect(page).to have_no_text(I18n.t("notifications.preferences.quiet_hours.allow_urgent_label"))
  end

  it "keeps the security type switch on and disabled" do
    user = sign_in_with_preferences
    visit edit_settings_notification_preferences_path
    security = switch_named("notification_preferences[notification_types][security]")

    expect([ security.checked?, security["aria-disabled"], stored_prefs(user).dig("notification_types", "security") ]).to eq([ true, "true", true ])
  end
end
