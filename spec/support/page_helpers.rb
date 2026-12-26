module PageHelpers
  def focused_text
    page.evaluate_script("document.activeElement.textContent.trim()")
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

  def dismiss_cookie_banner
    page.execute_script(<<~JS)
      document.querySelectorAll('[data-controller="biscuit"]').forEach(el => el.remove());
    JS
  end
end

RSpec.configure do |config|
  config.include PageHelpers, type: :system
end
