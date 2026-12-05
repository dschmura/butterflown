require "rails_helper"

RSpec.describe "A community's invitation message", type: :request, community_members: true, taking_part: true do
  it "lets an admin write it beside the welcome, and previews the email with them inviting" do
    community = lakeside
    admin = create(:user, first_name: "Ana", last_name: "Rivera")
    create(:membership, :admin, user: admin, workspace: community)

    sign_in(admin)

    patch workspace_settings_path(community), params: { workspace: { invitation_message: "%{inviter} saved you a seat at %{community}." } }
    expect(response).to redirect_to(edit_workspace_settings_path(community))
    expect(flash[:notice]).to eq(I18n.t("workspaces.settings.update.success"))
    get edit_workspace_settings_path(community)

    preview = parsed_page.at_css("figure[aria-labelledby=invitation-preview-caption]")
    expect(preview.text).to include("Ana Rivera saved you a seat at Lakeside School.")
    expect(preview.text).to include(I18n.t("invitation_mailer.invite.subject", app_name: I18n.t("application.name")),
                                    I18n.t("invitation_mailer.invite.expiry_note"))
  end

  it "refuses a placeholder it doesn't know, and says which" do
    community = lakeside
    admin = create(:user, first_name: "Ana", last_name: "Rivera")
    create(:membership, :admin, user: admin, workspace: community)

    sign_in(admin)

    patch workspace_settings_path(community), params: { workspace: { invitation_message: "Hi %{first_name}" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.css("[data-slot='error-summary'] li").map { |item| item.text.strip }).to eq([
      I18n.t("activerecord.errors.models.workspace.attributes.invitation_message.unknown_placeholder",
             placeholders: "%{first_name}", community: "%{community}", inviter: "%{inviter}")
    ])
    expect(community.reload.invitation_message).to be_nil
  end

  it "is the admins' to write, not a member's" do
    community = lakeside
    admin = create(:user, first_name: "Ana", last_name: "Rivera")
    create(:membership, :admin, user: admin, workspace: community)

    sign_in(member_in(community))

    patch workspace_settings_path(community), params: { workspace: { invitation_message: "Come along." } }

    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
    expect(community.reload.invitation_message).to be_nil
  end
end
