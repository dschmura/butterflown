require "rails_helper"

# Kills this worker's own Chrome, so the pair runs in a defined order: it IS a sequence. Without
# spec/support/browser_recovery.rb both fail; see /docs/developer/testing.
RSpec.describe "Browser recovery", :kills_its_browser, order: :defined, type: :system do
  killed = { pid: nil }

  def chrome_pid = page.driver.browser.process.pid

  it "gets a second run, on a new Chrome, when its Chrome dies" do
    visit new_session_path

    if killed[:pid].nil?
      killed[:pid] = chrome_pid
      Process.kill("KILL", killed[:pid])
      visit new_session_path # the dead browser raises here, and this run fails
    end

    expect(page).to have_css("main")
    expect(chrome_pid).not_to eq(killed[:pid])
  end

  it "runs the next example on a working Chrome" do
    visit new_session_path

    expect(page).to have_css("main")
    expect(chrome_pid).not_to eq(killed[:pid])
  end
end
