require "rails_helper"

RSpec.describe "A date picker from the keyboard and before it is saved", type: :system do
  def open_calendar = "[data-date-picker-target=popover][data-open=true]"
  def field = find("[data-date-picker-target=input]")
  def expect_the_form_to_send(date) = expect(page).to have_css("input[name='event[date]'][value='#{date}']", visible: :all)

  def server_shows(date, **given)
    allow(UI::DatePickerComponent).to receive(:new).and_wrap_original do |build, **options|
      build.call(**options, **given, value: Date.parse(date))
    end
  end

  def type_a_date
    visit "/rails/view_components/ui/date_picker_component/default"
    field.set("03/14/2031")
    cdp_press("Tab")
    expect_the_form_to_send "2031-03-14"
  end

  it "keeps a typed date when the page refreshes itself" do
    type_a_date

    2.times { refresh_this_page }

    expect(field.value).to eq("March 14, 2031")
    expect_the_form_to_send "2031-03-14"
  end

  it "keeps a date typed while the form was saving another" do
    type_a_date
    save_slowly("[data-date-picker-target=input]") do
      field.set("03/20/2031")
      cdp_press("Tab")
    end

    server_shows "2031-03-14"
    refresh_this_page

    expect(field.value).to eq("March 20, 2031")
    expect_the_form_to_send "2031-03-20"
  end

  { "with an id" => { id: "due-date" }, "without an id" => {} }.each do |name, given|
    it "keeps a date whose save was refused, #{name}, after the page shows the server's date again" do
      server_shows "2031-03-01", **given
      type_a_date
      save_slowly "[data-date-picker-target=input]", status: 422

      %w[2031-03-14 2031-03-05].each do |date|
        server_shows date, **given
        refresh_this_page

        expect(field.value).to eq("March 14, 2031")
        expect_the_form_to_send "2031-03-14"
      end
    end
  end

  it "goes back to the date it came with, in what the form sends too, when the form is reset" do
    type_a_date
    page.execute_script(<<~JS)
      const form = document.createElement("form")
      const picker = document.querySelector("[data-controller~=date-picker]")
      picker.before(form)
      form.append(picker)
      requestAnimationFrame(() => form.reset())
    JS

    expect(page).to have_field("Due date", with: "")
    expect_the_form_to_send ""
    expect(page).to have_no_css("[aria-pressed=true]", visible: :all)
  end

  it "closes when Tab leaves it" do
    visit "/rails/view_components/ui/date_picker_component/default"
    page.execute_script("document.querySelector('[data-controller~=date-picker]').insertAdjacentHTML('afterend', '<a href=\"#next\">Next</a>')")
    tab_until_focused "[data-date-picker-target=trigger]"
    cdp_press("Enter")
    expect(page).to have_css(open_calendar)

    tab_until_focused "a[href='#next']"

    expect(page).to have_no_css(open_calendar)
  end

  it "closes with Escape from its field" do
    visit "/rails/view_components/ui/date_picker_component/default"
    find("[data-date-picker-target=trigger]").click
    expect(page).to have_css(open_calendar)

    page.execute_script("document.querySelector('[data-date-picker-target=input]').focus()")
    cdp_press("Escape")

    expect(page).to have_no_css(open_calendar)
  end
end
