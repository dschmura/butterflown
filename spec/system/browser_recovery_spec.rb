require "rails_helper"

# Kills its own Chrome mid-example; spec/support/browser_recovery.rb must retry it on a new Chrome.
# Its events are marked deliberate and left out of the run's summary. See /docs/developer/testing.
RSpec.describe "Browser recovery", :kills_its_browser, type: :system do
  def retries_of_this_example
    BrowserRecovery.events.select { |event| event[:kind] == "retry" && event[:spec] == RSpec.current_example.location }
  end

  it "runs again on a new Chrome when its Chrome dies mid-example" do
    if retries_of_this_example.empty?
      Process.kill("KILL", page.driver.browser.process.pid)
      page.evaluate_script("1 + 1") # the dead browser raises here, failing the first run
    end

    expect(retries_of_this_example.sole[:error]).to start_with("Ferrum::DeadBrowserError")
    expect(page.evaluate_script("1 + 1")).to eq(2)
  end
end
