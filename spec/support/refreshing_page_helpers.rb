# A change by one member refreshes every open page in the workspace. The rename is that change here,
# because the new name in the sidebar shows the refresh has landed.
module RefreshingPageHelpers
  def open_subscribed_page(path)
    visit path

    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all, minimum: 2)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
  end

  def refresh_open_pages_of(workspace)
    workspace.update!(name: "Harbor Collective")

    expect(page).to have_css("[id^='workspace-name-heading']", text: workspace.name, wait: 15)
    expect(page).to have_no_css("html[aria-busy=true]")
  end
end

RSpec.configure do |config|
  config.include RefreshingPageHelpers, type: :system
end
