require "rails_helper"

# The quiet-hours hint lists urgent notifiers by these names; a missing one would
# render as a "translation missing" span next to a switch about delivery.
RSpec.describe "quiet hours urgent notifier names" do
  it "has a human name for every urgent notifier" do
    missing = ApplicationNotifier.urgent_notifiers.reject do |notifier|
      I18n.exists?("notifications.preferences.quiet_hours.urgent_names.#{notifier.notifier_key}")
    end

    expect(missing.map(&:name)).to be_empty
  end
end
