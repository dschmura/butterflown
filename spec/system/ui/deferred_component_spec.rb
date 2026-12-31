# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Deferred component", type: :system do
  def words(key) = I18n.t!("modelrails_ui.deferred.#{key}")

  # A frame stops being busy a moment before its answer is on the page.
  def expect_loaded(text)
    expect(page).to have_css("turbo-frame[complete]:not([busy])", text: text)
    expect(page).to have_css("[role='status']", exact_text: "")
  end

  # The request is caught on another thread, perhaps after the page says it is loading.
  def wait_for_request
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until yield }
  end

  def answer(request, html)
    request.respond(responseCode: 200, responseHeaders: { "Content-Type" => "text/html" }, body: html)
  end

  # Sends the request to a member who doesn't exist. The app answers by redirecting back to the page.
  def refuse(request, workspace)
    request.continue(url: request.url.sub(%r{/rails/.*}, edit_workspace_member_path(workspace, id: 0)))
  end

  { "default" => "1,204 visits this week", "own_placeholder" => "Ada Park" }.each do |scenario, arrives|
    it "#{scenario} loads by itself and passes AAA in both themes" do
      visit "/rails/view_components/ui/deferred_component/#{scenario}"

      expect_loaded(arrives)
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  it "says it is loading, holds the place, and goes quiet when the part arrives" do
    held = nil
    cdp_intercept("part=visits") { |request| held = request }
    visit "/rails/view_components/ui/deferred_component/default"

    expect(page).to have_css("[role='status']", exact_text: words("loading"))
    expect(page).to have_css("turbo-frame[busy] > [aria-hidden='true']")
    wait_for_request { held }
    held.continue

    expect_loaded("1,204 visits this week")
    expect(page).to have_no_css("turbo-frame > [aria-hidden='true']")
  end

  it "says so when the part can't load, and passes AAA in both themes" do
    visit "/rails/view_components/ui/deferred_component/cant_load"

    expect(page).to have_css("[role='alert']", exact_text: words("failed"))
    expect(page).to have_button(words("retry"))
    expect(ax_node_for("[data-deferred-target=retry]").dig("description", "value")).to eq(words("failed"))
    expect(page).to have_no_css("turbo-frame")
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "says so when the app sends the part back to its own page, and Try again asks for the part" do
    workspace = create(:workspace)
    sign_in_new_owner_of(workspace)
    is_refused = true
    cdp_intercept("part=visits") { |request| is_refused ? refuse(request, workspace) : request.continue }
    visit "/rails/view_components/ui/deferred_component/default"

    expect(page).to have_css("[role='alert']", exact_text: words("failed"))
    expect(page).to have_no_css("turbo-frame")

    is_refused = false
    click_button words("retry")

    expect_loaded("1,204 visits this week")
  end

  # Turbo empties a frame whose answer asks for the address it came from.
  it "says so when the part is answered with its own page before the script has started" do
    held = nil
    cdp_intercept("deferred_controller") { |request| held = request }
    cdp_intercept("part=visits") { |request| answer(request, "<turbo-frame id=\"visits\" src=\"#{request.url}\"></turbo-frame>") }
    # `visit` would wait for the script held above.
    page.visit "/rails/view_components/ui/deferred_component/default"
    expect(page).to have_css("turbo-frame[complete]", exact_text: "", visible: :all)
    wait_for_request { held }
    held.continue

    expect(page).to have_css("[role='alert']", exact_text: words("failed"))
    expect(page).to have_button(words("retry"))
  end

  it "keeps what had loaded when a refresh sends the part back to its own page" do
    workspace = create(:workspace)
    sign_in_new_owner_of(workspace)
    visit "/rails/view_components/ui/deferred_component/default"
    expect_loaded("1,204 visits this week")
    cdp_intercept("part=visits") { |request| refuse(request, workspace) }

    refresh_this_page

    expect(page).to have_css("[role='alert']", exact_text: words("failed"))
    expect(page).to have_css("turbo-frame", exact_text: "1,204 visits this week")
  end

  it "loads with Try again, and focus goes to what arrived" do
    is_down = true
    cdp_intercept("part=visits") { |request| is_down ? request.abort : request.continue }
    visit "/rails/view_components/ui/deferred_component/default"
    expect(page).to have_css("[role='alert']", exact_text: words("failed"))
    cdp_press("Tab")
    expect(focused_text).to eq(words("retry"))

    is_down = false
    cdp_press("Enter")

    expect_loaded("1,204 visits this week")
    expect(page).to have_no_button(words("retry"))
    expect(page).to have_css("[role='alert']", exact_text: "")
    expect(focused_text).to eq("1,204 visits this week")
  end

  it "keeps what had loaded, and asks for anything new, when the page refreshes itself" do
    visit "/rails/view_components/ui/deferred_component/default"
    expect_loaded("1,204 visits this week")
    held = nil
    cdp_intercept("part=visits") { |request| held = request }

    refresh_this_page

    expect(page).to have_css("turbo-frame[busy]", text: "1,204 visits this week")
    expect(page).to have_css("[role='status']", exact_text: "")
    wait_for_request { held }
    answer(held, '<turbo-frame id="visits">1,310 visits this week</turbo-frame>')
    expect_loaded("1,310 visits this week")
  end

  it "keeps what someone typed in it when the page refreshes itself" do
    note = '<form><label for="note">Note</label> <input id="note" class="min-h-input"></form>'
    cdp_intercept("part=visits") { |request| answer(request, "<turbo-frame id=\"visits\">#{note}</turbo-frame>") }
    visit "/rails/view_components/ui/deferred_component/default"
    find_field("Note").click
    cdp_browser.keyboard.type("Busy on Monday")

    refresh_this_page

    expect(page).to have_field("Note", with: "Busy on Monday", focused: true)
  end
end
