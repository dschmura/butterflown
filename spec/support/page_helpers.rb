module PageHelpers
  def focused_text
    page.evaluate_script("document.activeElement.textContent.trim()")
  end

  # Focus lands on a refused form's error summary a tick after it renders: wait for it before any one-shot
  # read of document.activeElement or the accessibility tree.
  def expect_error_summary_focused
    expect(page).to have_css("[data-slot='error-summary']:focus")
  end

  # The magic-link registration form: names when given, submitted.
  def register_through_form(first_name: nil, last_name: nil)
    fill_in I18n.t("magic_link_callbacks.new_registration.first_name_label"), with: first_name if first_name
    fill_in I18n.t("magic_link_callbacks.new_registration.last_name_label"), with: last_name if last_name
    click_button I18n.t("magic_link_callbacks.new_registration.submit")
  end

  # Where Tab goes from the page's last control is up to the browser, and differs between systems.
  def add_a_button_after_everything
    page.execute_script(<<~JS)
      const button = Object.assign(document.createElement("button"), { textContent: "After" })
      button.style.padding = "1rem"
      document.body.append(button)
    JS
  end

  def focused_text_after(*keys)
    keys.map do |key|
      cdp_press(key)
      focused_text
    end
  end

  def answer_clipboard_with(answer)
    page.execute_script(<<~JS)
      window.copied = []
      Object.defineProperty(navigator, "clipboard", { configurable: true, value: {
        writeText: (text) => { window.copied.push(text); return Promise.#{answer} }
      } })
    JS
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
