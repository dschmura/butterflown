require "rails_helper"

# An audit scores the page the user lands on, so a Turbo visit still in flight is waited out.
# Without the wait, axe reads Turbo's aria-busy on <html> as an aria-allowed-attr violation.
RSpec.describe "Axe audit waits for Turbo", type: :system do
  def mark_document_busy_for(milliseconds)
    page.execute_script(<<~JS)
      document.documentElement.setAttribute("aria-busy", "true");
      setTimeout(() => document.documentElement.removeAttribute("aria-busy"), #{milliseconds});
    JS
  end

  it "audits after a visit in flight finishes, not during it" do
    visit new_session_path
    mark_document_busy_for(400)

    expect(axe_clean?).to be(true), axe_violations.join("\n")
  end

  # Busy only once the audit has begun: the memo key is the quiet page, so the retry must not reuse it.
  it "re-audits when a visit starts during the audit itself" do
    visit new_session_path
    page.execute_script(<<~JS)
      const original = window.axe.run.bind(window.axe);
      window.axe.run = (...args) => {
        document.documentElement.setAttribute("aria-busy", "true");
        setTimeout(() => document.documentElement.removeAttribute("aria-busy"), 400);
        window.axe.run = original;
        return original(...args);
      };
    JS

    expect(axe_clean?).to be(true), axe_violations.join("\n")
  end

  it "waits again before the second theme's audit" do
    visit new_session_path
    ensure_light_mode
    expect(axe_clean?).to be(true)

    mark_document_busy_for(400)

    expect(axe_clean_in_both_themes?).to be(true), axe_violations_in_both_themes.join("\n")
  end
end
