require "rails_helper"

RSpec.describe "The command palette from the keyboard", type: :system do
  def open_palettes = page.all("[role=dialog][aria-modal=true]").size

  def open_with_the_keyboard
    visit "/rails/view_components/ui/command_component/default"
    find_button("⌘K").execute_script("this.focus()")
    cdp_press("Enter")
    expect(page).to have_css("[role=combobox]:focus")
  end

  it "gives focus back to the button that opened it" do
    open_with_the_keyboard

    cdp_press("Escape")

    expect(page).to have_no_css("[role=combobox]")
    expect(focused_text).to eq("⌘K")
  end

  it "keeps Tab inside while it is open" do
    open_with_the_keyboard

    cdp_press("Shift+Tab")
    expect(focused_text).to eq("Invite teammate")
    cdp_press("Tab")

    expect(page).to have_css("[role=combobox]:focus")
  end

  it "opens one palette when the page has two" do
    visit "/rails/view_components/ui/command_component/two_on_a_page"

    cdp_press("Control+k")
    expect(page).to have_css("[role=combobox]:focus")
    expect(open_palettes).to eq(1)

    cdp_press("Control+k")
    expect(page).to have_no_css("[role=combobox]")
  end

  it "stays open when Escape closes a dialog on top of it" do
    open_with_the_keyboard
    page.execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend", "<dialog aria-label='Notice'><button>Got it</button></dialog>")
      document.querySelector("dialog").showModal()
    JS

    cdp_press("Escape")
    expect(page).to have_no_css("dialog[open]")
    expect(page).to have_css("[role=combobox]")

    cdp_press("Escape")
    expect(page).to have_no_css("[role=combobox]")
  end
end
