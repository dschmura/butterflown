require "rails_helper"

RSpec.describe "Joining a community, at its edges", type: :request, community_members: true, taking_part: true do
  def register(token, **user)
    post magic_link_callback_path(token: token), params: { user: { first_name: "Rosa", last_name: "Lind", **user } }
  end

  def finished(membership)
    membership.welcomed!
    membership.accept_guidelines!
    membership.choose_mention_setting!("approve")
    membership.finish_profile(first_name: "Rosa", last_name: "Lind", arrived_year: "1994", left_year: "1997")
    membership
  end

  describe "an invitation that can't be used by the time they sign up" do
    it "makes the account but no membership, when the invitation expired between its page and the sign-up" do
      community = lakeside
      admin = member_in(community, :admin)
      member_role = Role.system_default!("member")

      invitation = community.invitations.create!(email: "rosa@example.com", role: member_role, invited_by: admin)
      get accept_invitation_path(token: invitation.token)
      token = MagicLinkToken.create_for_email("rosa@example.com")

      travel_to(invitation.expires_at + 1.minute) { register(token) }

      expect(community.memberships.where(user: User.where(email_address: "rosa@example.com"))).to be_empty
    end

    it "turns a used invitation away at its page, before any sign-up" do
      community = lakeside
      admin = member_in(community, :admin)
      member_role = Role.system_default!("member")

      invitation = community.invitations.create!(email: "rosa@example.com", role: member_role, invited_by: admin)
      invitation.accept!(create(:user, email_address: "rosa@example.com"))

      get accept_invitation_path(token: invitation.token)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t("invitation_accepts.expired_or_used"))
    end
  end

  it "admits nobody through an invitation meant for another address, so there are no steps to take" do
    community = lakeside
    admin = member_in(community, :admin)
    member_role = Role.system_default!("member")

    invitation = community.invitations.create!(email: "rosa@example.com", role: member_role, invited_by: admin)
    someone_else = create(:user, email_address: "ben@example.com")
    sign_in(someone_else)

    post accept_invitation_path(token: invitation.token)

    expect(flash[:alert]).to eq(I18n.t("invitation_accepts.create.email_mismatch"))
    get workspace_joining_path(community)
    expect(response).to redirect_to(workspaces_path)
    expect(flash[:alert]).to eq(I18n.t("workspaces.not_found"))
  end

  describe "replays" do
    it "records the code of conduct once, however often the agreement is sent" do
      community = lakeside
      admin = member_in(community, :admin)
      member_role = Role.system_default!("member")
      newcomer = create(:user)
      membership = community.admit(newcomer, role: member_role, granted_by: admin)
      sign_in(newcomer)

      membership.welcomed!

      2.times { patch workspace_joining_path(community), params: { step: "guidelines", agree: "1" } }

      expect(CodeOfConductAcceptance.where(user: newcomer, workspace: community).count).to eq(1)
      expect(response).to redirect_to(workspace_joining_path(community))
    end

    it "changes nothing when a step is sent again after they finished" do
      community = lakeside
      admin = member_in(community, :admin)
      member_role = Role.system_default!("member")
      newcomer = create(:user)
      membership = community.admit(newcomer, role: member_role, granted_by: admin)
      sign_in(newcomer)

      finished(membership)

      patch workspace_joining_path(community), params: { step: "welcome" }
      expect(response).to redirect_to(workspace_path(community))
      patch workspace_joining_path(community), params: { step: "profile", profile: { first_name: "X", last_name: "Y", arrived_year: "2000", left_year: "2001" } }

      expect(response).to redirect_to(workspace_path(community))
      expect(membership.reload).to have_attributes(joining_step: nil, arrived_year: 1994, left_year: 1997)
      expect(newcomer.reload.first_name).to eq("Rosa")
    end
  end

  describe "the gate" do
    it "says why it sent them to the steps, unless a notice on its way already does" do
      community = lakeside
      admin = member_in(community, :admin)
      member_role = Role.system_default!("member")
      author = member_in(community)
      memory = community_memory(community, author)
      newcomer = create(:user)
      memory
      community.admit(newcomer, role: member_role, granted_by: admin)
      sign_in(newcomer)

      get workspace_path(community)
      expect(flash[:notice]).to eq(I18n.t("sessions.create.success"))
      expect(flash[:finish_joining]).to be_nil
      follow_redirect!

      get workspace_path(community)

      expect(response).to redirect_to(workspace_joining_path(community))
      expect(flash[:finish_joining]).to eq(I18n.t("workspaces.joinings.finish_first"))
      follow_redirect!
      expect(parsed_page.at_css("[role=status][data-joining-gate]").text.strip).to eq(I18n.t("workspaces.joinings.finish_first"))
    end

    it "holds every kind of page and request in the community" do
      community = lakeside
      admin = member_in(community, :admin)
      member_role = Role.system_default!("member")
      author = member_in(community)
      memory = community_memory(community, author)
      newcomer = create(:user)
      memory
      community.admit(newcomer, role: member_role, granted_by: admin)
      sign_in(newcomer)

      requests = {
        "edit" => -> { get edit_workspace_memory_path(community, memory) },
        "flag" => -> { get new_workspace_flag_path(community, flaggable_type: "Memory", flaggable_id: memory.id) },
        "reflect" => -> { get new_workspace_memory_reflection_path(community, memory) },
        "members" => -> { get workspace_members_path(community) },
        "comment" => -> { post workspace_memory_comments_path(community, memory), params: { comment: { words: "Hello." } } },
        "turbo stream" => -> { post workspace_memory_comments_path(community, memory), params: { comment: { words: "Hello." } }, as: :turbo_stream },
        "json" => -> { get workspace_members_path(community), as: :json }
      }

      requests.each do |kind, request|
        request.call
        expect(response).to redirect_to(workspace_joining_path(community)), "#{kind} was not held at the gate"
      end
      expect(Comment.count).to eq(0)
    end
  end

  describe "Keep as a draft" do
    def draft_with(visibility:, person_ids: [], community:)
      post workspace_memories_path(community), params: { draft: "1", memory: { visibility: visibility, person_ids: [ "", *person_ids ],
        own_resources_attributes: { "0" => { kind: "written_reflection", words: "The cedar boathouse." } } } }
    end

    it "keeps a memory meant for the whole community to its author" do
      community = lakeside
      author = member_in(community)
      sign_in(author)

      draft_with(visibility: "community", community:)

      expect(Memory.unscoped.sole.visibility).to eq("only_me")
      expect(Memory.visible_to(member_in(community))).to be_empty
    end

    it "saves the draft whatever people were chosen, someone hidden or no member at all among them" do
      community = lakeside
      author = member_in(community)
      sign_in(author)

      stranger = create(:user)
      blocked = member_in(community)
      Block.create!(workspace: community, blocker: author, blocked: blocked)

      draft_with(visibility: "specific_people", person_ids: [ blocked.id.to_s, stranger.id.to_s ], community:)

      memory = Memory.unscoped.sole
      expect(memory).to have_attributes(visibility: "only_me", person_ids: [])
      expect(Memory.visible_to(blocked)).to be_empty
      expect(Memory.visible_to(stranger)).to be_empty
    end
  end
end
