require "rails_helper"

RSpec.describe "Leaving an open popover", type: :system do
  def open_from_the_keyboard
    visit "/rails/view_components/ui/popover_component/basic"
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")
    find_button("Open popover").execute_script("this.focus()")
    cdp_press("Enter")
    expect(page).to have_link("Sign out")
  end

  def open_in_a_dialog
    visit "/rails/view_components/ui/popover_component/basic"
    page.execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend", "<dialog aria-label='Settings' class='bg-surface-raised text-text-body'></dialog>")
      const dialog = document.querySelector("dialog")
      dialog.append(document.querySelector("[data-controller=floating]"))
      dialog.showModal()
    JS
    click_button "Open popover"
    expect(page).to have_link("Sign out")
  end

  it "tabbing out closes it" do
    open_from_the_keyboard

    2.times { cdp_press("Tab") }
    expect(focused_text).to eq("Sign out")
    expect(page).to have_link("Sign out")
    cdp_press("Tab")

    expect(focused_text).to eq("Elsewhere")
    expect(page).to have_no_link("Sign out")
  end

  it "a click elsewhere keeps the focus it moved" do
    open_from_the_keyboard

    click_button "Elsewhere"

    expect(page).to have_no_link("Sign out")
    expect(focused_text).to eq("Elsewhere")
  end

  it "Escape closes it and leaves the dialog it is in open" do
    open_in_a_dialog

    cdp_press("Escape")

    expect(page).to have_no_link("Sign out")
    expect(page).to have_css("dialog[open]")
  end

  it "Escape closes it, and not the dialog it is in, when focus is on nothing" do
    open_in_a_dialog
    page.execute_script("document.activeElement.blur()")

    cdp_press("Escape")

    expect(page).to have_no_link("Sign out")
    expect(page).to have_css("dialog[open]")
  end
end
