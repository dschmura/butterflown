require "rails_helper"

RSpec.describe Workspace::InvitationMessage, community_members: true do
  it "names the community and the inviter by name when the admins have written nothing" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")

    expect(community.invitation_message_for(inviter: inviter))
      .to eq(I18n.t("workspaces.invitation_message.default", inviter: "Ana Rivera", community: "Lakeside School", app_name: I18n.t("application.name")))
  end

  it "fills %{community} and %{inviter} into the admins' own words" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")

    community.update!(invitation_message: "%{inviter} thinks you belong at %{community}.\n\nCome and see.")

    expect(community.invitation_message_for(inviter: inviter)).to eq("Ana Rivera thinks you belong at Lakeside School.\n\nCome and see.")
  end

  it "fills them as words, so a name with a percent sign or braces in it stays as typed" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")

    community.update!(name: "100% %{inviter} Club", invitation_message: "Join %{community}, from %{inviter}.")

    expect(community.invitation_message_for(inviter: inviter)).to eq("Join 100% %{inviter} Club, from Ana Rivera.")
  end

  it "refuses a placeholder it doesn't know, naming it" do
    community = lakeside

    community.invitation_message = "Hello %{name}, join %{community} %{secret}."

    expect(community).not_to be_valid
    expect(community.errors[:invitation_message]).to eq([
      I18n.t("activerecord.errors.models.workspace.attributes.invitation_message.unknown_placeholder",
             placeholders: "%{name}, %{secret}", community: "%{community}", inviter: "%{inviter}")
    ])
  end

  it "keeps to its length limit" do
    community = lakeside

    community.invitation_message = "a" * (Workspace::InvitationMessage::LIMIT + 1)

    expect(community).not_to be_valid
    expect(community.errors.details[:invitation_message]).to include(a_hash_including(error: :too_long))
  end

  it "goes back to the default when the admins clear it" do
    community = lakeside

    community.update!(invitation_message: "  ")

    expect(community.reload.invitation_message).to be_nil
  end
end
