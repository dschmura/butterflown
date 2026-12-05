require "rails_helper"

# A mid-example audit landing while Turbo marks <html> aria-busy for a visit in flight reported aria-busy as
# an ARIA error; every audit now waits for the page to settle first, as teardown's always has.
RSpec.describe "An axe audit waits for Turbo to settle", type: :system do
  it "audits the page once a visit in flight has finished, not the busy moment before" do
    allow(Rails.configuration.x.code_of_conduct).to receive(:required).and_return(true)
    visit code_of_conduct_path
    page.execute_script(<<~JS)
      document.documentElement.setAttribute("aria-busy", "true")
      setTimeout(() => document.documentElement.removeAttribute("aria-busy"), 400)
    JS

    expect(axe_clean_in_both_themes?).to be(true), axe_violations_in_both_themes.join("\n")
  end
end
