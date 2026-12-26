require "rails_helper"

RSpec.describe "Toasts while the page refreshes itself", type: :system do
  def errors = page.all("#toast-cards [role=alert]", visible: :all).map { |toast| toast.text(:all) } # also while it fades in
  def refused = I18n.t("invitations.recipient_limit", count: Invitation.recipient_daily_limit)

  def open_the_members_page_with_an_invitation
    workspace = create(:workspace, name: "Harbor")
    owner = sign_in_new_owner_of(workspace)
    create(:invitation, invitable: workspace, role: Role.system_default!("member"), email: "invitee@example.com", invited_by: owner)
    open_subscribed_page workspace_members_path(workspace)
    dismiss_cookie_banner
    workspace
  end

  def resend_and_be_refused
    allow(EmailRecipientThrottle).to receive(:allow!).and_return(false)
    click_button I18n.t("workspaces.members.index.pending_invitations.resend_aria", email: "invitee@example.com")
    expect(page).to have_css("#toast-cards [role=alert]", text: refused)
  end

  def record_what_the_regions_announce
    page.execute_script(<<~JS)
      window.announced = []
      document.querySelectorAll("#toast-pills, #toast-cards").forEach((region) => {
        new MutationObserver((changes) => changes.forEach(({ addedNodes }) => addedNodes.forEach((node) => {
          if (node.nodeType === Node.ELEMENT_NODE) window.announced.push(node.innerText.trim())
        }))).observe(region, { childList: true })
      })
    JS
  end

  it "keeps an error until it is dismissed, and doesn't bring it back" do
    workspace = open_the_members_page_with_an_invitation
    resend_and_be_refused

    refresh_open_pages_of(workspace)
    expect(errors).to eq([ refused ])

    within("#toast-cards") { click_button I18n.t("toasts.close") }
    expect(page).to have_no_css("#toast-cards [role=alert]", visible: :all)
    refresh_this_page
    expect(errors).to be_empty
  end

  it "replaces an old error with the result of what the person does next, and announces only that" do
    open_the_members_page_with_an_invitation
    resend_and_be_refused
    record_what_the_regions_announce

    click_button I18n.t("workspaces.members.index.pending_invitations.revoke_aria", email: "invitee@example.com")

    revoked = I18n.t("workspaces.invitations.destroy.revoked")
    expect(page).to have_css("#toast-pills [role=status]", text: revoked, count: 1)
    expect(errors).to be_empty
    expect(page.evaluate_script("window.announced")).to eq([ revoked ])
  end

  it "shows the same error once when it comes again, and announces it again" do
    open_the_members_page_with_an_invitation
    resend_and_be_refused
    record_what_the_regions_announce

    resend_and_be_refused
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until page.evaluate_script("window.announced.length") == 1 }

    expect(errors).to eq([ refused ])
  end

  it "leaves them behind on a visit to another page" do
    workspace = open_the_members_page_with_an_invitation
    resend_and_be_refused

    page.execute_script("Turbo.visit(arguments[0])", workspace_projects_path(workspace))
    expect(page).to have_current_path(workspace_projects_path(workspace))

    expect(errors).to be_empty
  end

  it "replaces a toast the page showed by itself with the result of what the person does next" do
    sign_in_via_cookie(create(:user))
    visit "/draft_harness"
    dismiss_cookie_banner
    click_button "How long does it take?"
    expect(errors).to eq([ "Saving takes a minute" ])
    refresh_this_page
    expect(errors).to eq([ "Saving takes a minute" ])

    page.execute_script(<<~JS)
      document.head.insertAdjacentHTML("beforeend", '<meta name="turbo-refresh-method" content="morph">')
      document.getElementById("harness-main").action += "?pass=1"
    JS
    click_button "Save", exact: true

    expect(page).to have_css("#toast-pills [role=status]", text: "Saved", count: 1)
    expect(errors).to be_empty
  end
end
