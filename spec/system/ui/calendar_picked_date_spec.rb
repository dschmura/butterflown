require "rails_helper"

RSpec.describe "A date picked in a calendar that a form sends", type: :system do
  def value_to_send = find("input[name='event[date]']", visible: :all).value
  def pressed_days = page.all("[aria-pressed=true]").map { |day| day["data-calendar-date-param"] }

  def pick_the_twentieth
    allow(UI::CalendarComponent).to receive(:new).and_wrap_original { |build, **options| build.call(**options, name: "event[date]") }
    visit "/rails/view_components/ui/calendar_component/default"
    find("[data-calendar-date-param='2026-06-20']").click
    expect(value_to_send).to eq("2026-06-20")
  end

  def send_it_in_a_form
    cdp_intercept("/save_the_date") { |request| request.respond(responseCode: 204) }
    page.evaluate_async_script(<<~JS)
      const form = Object.assign(document.createElement("form"), { method: "post", action: "/save_the_date" })
      const calendar = document.querySelector("[data-controller~=calendar]")
      calendar.before(form)
      form.append(calendar)
      form.addEventListener("turbo:submit-end", ({ detail }) => arguments[0](detail.success))
      requestAnimationFrame(() => form.requestSubmit())
    JS
  end

  it "stays when the page refreshes itself" do
    pick_the_twentieth

    2.times { refresh_this_page }

    expect(value_to_send).to eq("2026-06-20")
    expect(pressed_days).to eq(%w[2026-06-20])
  end

  it "gives way to the server's date once its form has been sent" do
    pick_the_twentieth
    send_it_in_a_form

    refresh_this_page

    expect(value_to_send).to eq("2026-06-15")
  end
end
