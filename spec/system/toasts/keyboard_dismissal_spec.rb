require "rails_helper"

RSpec.describe "Dismissing an error toast", type: :system do
  def focused = cdp_evaluate("document.activeElement.closest('[role=alert]')?.innerText.trim() ?? document.activeElement.id")

  def open_a_page_with_an_error
    visit omniauth_failure_path
    dismiss_cookie_banner
    expect(page).to have_css("#toast-cards [role=alert]", count: 1)
  end

  def add_a_second_error
    stream = ApplicationController.render(inline: <<~ERB)
      <%= turbo_stream.append("toast-cards") { render("shared/toast_card", type: :error, message: "Second problem") } %>
    ERB
    page.execute_script("Turbo.renderStreamMessage(arguments[0])", stream)
    expect(page).to have_css("#toast-cards [role=alert]", count: 2)
  end

  def focus_a_field_then_the_first_error
    field = find("#main-content input[type=email]")
    field.click # the browser reports no focus changes until the page has been used
    page.execute_script("document.querySelector('#toast-cards button').focus()")
    field["id"]
  end

  def hold_enter
    [ false, true, true ].each { |repeat| send_enter("keyDown", autoRepeat: repeat, text: "\r") }
    send_enter("keyUp")
  end

  def send_enter(type, **options)
    cdp_command("Input.dispatchKeyEvent", type: type, key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, **options)
  end

  it "moves focus to the next one from the keyboard, then back to where it was" do
    open_a_page_with_an_error
    add_a_second_error
    field = focus_a_field_then_the_first_error

    cdp_press("Enter")
    expect(page).to have_css("#toast-cards [role=alert]", count: 1, visible: :all)
    expect(focused).to eq("Second problem")

    cdp_press("Enter")
    expect(page).to have_no_css("#toast-cards [role=alert]", visible: :all)
    expect(focused).to eq(field)
  end

  it "presses nothing else while the key is held" do
    open_a_page_with_an_error
    add_a_second_error
    focus_a_field_then_the_first_error

    hold_enter

    expect(page).to have_css("#toast-cards [role=alert]", count: 1, visible: :all)
    expect(focused).to eq("Second problem")
  end

  it "moves focus nowhere with the mouse" do
    open_a_page_with_an_error
    add_a_second_error

    first("#toast-cards button").click

    expect(page).to have_css("#toast-cards [role=alert]", count: 1, visible: :all)
    expect(cdp_evaluate("document.activeElement === document.body")).to be(true)
  end
end
