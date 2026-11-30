module PageHelpers
  def focused_text
    page.evaluate_script("document.activeElement.textContent.trim()")
  end

  # Focus lands on a refused form's error summary a tick after it renders: wait for it before any one-shot
  # read of document.activeElement or the accessibility tree.
  def expect_error_summary_focused
    expect(page).to have_css("[data-slot='error-summary']:focus")
  end

  # The magic-link registration form: names when given, the code of conduct ticked (and seen ticked), submitted.
  def register_through_form(first_name: nil, last_name: nil)
    fill_in I18n.t("magic_link_callbacks.new_registration.first_name_label"), with: first_name if first_name
    fill_in I18n.t("magic_link_callbacks.new_registration.last_name_label"), with: last_name if last_name
    agreement = I18n.t("magic_link_callbacks.new_registration.code_of_conduct_label", app_name: I18n.t("application.name"))
    check agreement
    expect(page).to have_checked_field(agreement)
    click_button I18n.t("magic_link_callbacks.new_registration.submit")
  end

  def dismiss_cookie_banner
    page.execute_script(<<~JS)
      document.querySelectorAll('[data-controller="biscuit"]').forEach(el => el.remove());
    JS
  end
end

RSpec.configure do |config|
  config.include PageHelpers, type: :system
end
