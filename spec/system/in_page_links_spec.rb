# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Links to a place on the same page", type: :system do
  def open_a_form
    sign_in_via_cookie(create(:user))
    visit "/workspaces/new"
    # A test window is in the background, where `:focus` matches nothing.
    cdp_command("Emulation.setFocusEmulationEnabled", enabled: true)
  end

  it "keep what is typed when somebody skips to the content" do
    open_a_form
    find("#workspace_name").set("Half a name")

    page.execute_script("document.querySelector(`a[href='#main-content']`).focus()")
    cdp_press("Enter")

    expect(page).to have_css("#main-content:focus")
    expect(page).to have_current_path(/#main-content\z/, url: true)
    expect(find("#workspace_name").value).to eq("Half a name")
  end

  it "lead from an error to its field, and the error stays" do
    open_a_form
    find("form[action='/workspaces'] [type='submit']").click
    expect(page).to have_css("[data-slot='error-summary']:focus")

    cdp_press("Tab")
    cdp_press("Enter")

    expect(page).to have_css("#workspace_name[aria-invalid='true']:focus")
    expect(page).to have_css("[data-slot='error-summary']")
  end

  it "work when the address of the page is written out" do
    open_a_form
    find("#workspace_name").set("Half a name")

    page.execute_script(<<~JS)
      const link = Object.assign(document.createElement("a"), { href: "/workspaces/new#main-content", textContent: "Content" })
      document.querySelector("#main-content").prepend(link)
      link.focus()
    JS
    cdp_press("Enter")

    expect(page).to have_css("#main-content:focus")
    expect(find("#workspace_name").value).to eq("Half a name")
  end

  it "leave a link to the page itself to Turbo, which loads it again" do
    open_a_form
    find("#workspace_name").set("Half a name")

    page.execute_script(<<~JS)
      const link = Object.assign(document.createElement("a"), { href: "/workspaces/new", textContent: "Again" })
      document.querySelector("#main-content").prepend(link)
      link.focus()
    JS
    cdp_press("Enter")

    expect(page).to have_field("workspace_name", with: "")
  end
end
