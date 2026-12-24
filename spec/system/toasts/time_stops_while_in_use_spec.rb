require "rails_helper"

RSpec.describe "The time of a toast that is in use", type: :system do
  def pill = "#toast-pills [role=status]"
  def share_of_the_bar_left = cdp_evaluate("parseFloat(document.querySelector('#toast-pills [data-toast-pill-target=progress]').style.width)")

  def show_one_for_two_seconds
    toasts = Rails.application.config.toasts
    allow(Rails.application.config).to receive(:toasts)
      .and_return(toasts.merge(timing: toasts[:timing].merge(min_ms: 2000, max_ms: 2000)))
    cdp_emulate_reduced_motion
    visit new_session_path
    page.execute_script("Turbo.renderStreamMessage(arguments[0])", ApplicationController.render(inline: <<~ERB))
      <%= turbo_stream.append("toast-pills") { render("shared/toast_pill", type: :success, message: safe_join([ "Saved. ", link_to("Undo", "#undo") ])) } %>
    ERB
  end

  it "stops under the mouse and goes on from there" do
    show_one_for_two_seconds
    find(pill).hover
    sleep 2.5 # longer than the toast has, so a clock that runs on would be out of time
    expect(share_of_the_bar_left).to be_between(40, 100)

    cdp_browser.mouse.move(x: 5, y: 1300)
    sleep 0.6 # time in which it would wrongly leave

    expect(page).to have_css(pill, wait: 0)
    expect(page).to have_no_css(pill)
  end

  it "stops while focus is in it, also when the mouse leaves" do
    show_one_for_two_seconds
    find(pill).hover
    page.execute_script("document.querySelector('#toast-pills a').focus()")
    cdp_browser.mouse.move(x: 5, y: 1300)
    sleep 2.8 # longer than the toast has
    expect(page).to have_css(pill, wait: 0)

    page.execute_script("document.activeElement.blur()")

    expect(page).to have_no_css(pill)
  end
end
