require "rails_helper"

# A product decision (2026-11-30): the admins write the invitation's message; the subject, the links and the expiry
# note are fixed.
RSpec.describe "A community's invitation email", type: :mailer, community_members: true do
  def mail(invitation:) = InvitationMailer.with(invitation: invitation).invite

  it "has the fixed subject, which never names the community" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"), invited_by: inviter)

    expect(mail(invitation:).subject).to eq("You've been invited to join a community on Butterflown.")
  end

  it "opens with the default naming the community and the inviter, by name" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"), invited_by: inviter)

    expect(mail(invitation:).text_part.body.to_s).to include("Ana Rivera has invited you to join Lakeside School on Butterflown.")
  end

  it "shows the admins' own message as plain text, then the fixed links and the 14-day expiry note" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"), invited_by: inviter)

    community.update!(invitation_message: %(%{inviter} says: come row with us at %{community}.\n<a href="https://evil.example">click</a>))

    text = mail(invitation:).text_part.body.to_s
    html = Nokogiri::HTML(mail(invitation:).html_part.body.to_s)

    expect(text).to include("Ana Rivera says: come row with us at Lakeside School.")
    expect(html.css("a[href='https://evil.example']")).to be_empty
    expect(html.text).to include(%(<a href="https://evil.example">click</a>))
    [ accept_invitation_url(token: invitation.token), decline_invitation_url(token: invitation.token) ].each do |url|
      expect(text).to include(url)
      expect(html.at_css("a[href='#{url}']")).to be_present
    end
    expect(html.css("a").map(&:text)).to include(I18n.t("invitation_mailer.invite.block_action"))
    expect(text).to include(I18n.t("invitation_mailer.invite.expiry_note"))
    expect(I18n.t("invitation_mailer.invite.expiry_note")).to include("14 days")
  end

  it "keeps an invitation open for 14 days, and its don't-invite-me link as long" do
    community = lakeside
    inviter = create(:user, first_name: "Ana", last_name: "Rivera")
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"), invited_by: inviter)

    expect(invitation.expires_at).to be_within(1.minute).of(14.days.from_now)
    expect(Invitation::BLOCK_TOKEN_LIFETIME).to eq(Invitation::LIFETIME)
  end
end
