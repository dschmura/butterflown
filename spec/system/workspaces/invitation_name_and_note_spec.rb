require "rails_helper"

RSpec.describe "Inviting someone by name, with a note", type: :system do
  it "sends a named invitation with a note, which the invitee reads on the invitation page" do
    owner = create(:membership, :owner)
    sign_in_via_cookie(owner.user)

    visit new_workspace_invitation_path(owner.workspace)
    fill_in I18n.t("workspaces.invitations.new.name_label"), with: "Cleo Hart"
    fill_in I18n.t("workspaces.invitations.new.emails_label"), with: "cleo@example.com"
    fill_in I18n.t("workspaces.invitations.new.note_label"), with: "We met at the planning day."
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations on the invite form: #{axe_violations_in_both_themes(axe_options).join("\n")}"
    click_button I18n.t("workspaces.invitations.new.submit")

    expect(page).to have_text("1 invitation sent.")
    expect(page).to have_css("tr", text: "Cleo Hart")
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations on the Members page: #{axe_violations_in_both_themes(axe_options).join("\n")}"

    visit accept_invitation_path(token: Invitation.find_by!(email: "cleo@example.com").token)

    expect(page).to have_css("blockquote", text: "We met at the planning day.")
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations on the invitation page: #{axe_violations_in_both_themes(axe_options).join("\n")}"
  end
end
