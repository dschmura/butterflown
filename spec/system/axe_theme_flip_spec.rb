require "rails_helper"

RSpec.describe "Axe theme flip", type: :system do
  it "lands on the dark theme's colours without starting a transition" do
    visit new_session_path
    page.execute_script(<<~JS)
      window.__transitionsStarted = 0;
      document.addEventListener("transitionrun", () => window.__transitionsStarted++, true);
    JS

    ensure_dark_mode
    flipped_background = page.evaluate_script("getComputedStyle(document.body).backgroundColor")
    started = page.evaluate_script("window.__transitionsStarted")
    visit new_session_path

    expect(started).to eq(0)
    expect(page.evaluate_script("getComputedStyle(document.body).backgroundColor")).to eq(flipped_background)
  end
end
