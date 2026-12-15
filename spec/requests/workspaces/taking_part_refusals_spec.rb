require "rails_helper"

# Every way in that should be shut: who may not act, what changed since the page was read, and ids that belong
# to someone else. Each is refused, and nothing changes.
RSpec.describe "Taking part, refused", type: :request, community_members: true, taking_part: true do
  def attempt_all(person, memory:, community:, reflection:)
    sign_in(person)
    flag_for_admins(community, "Memory", memory.id)
    flag_for_admins(community, "MemoryResource", reflection.id)
    post workspace_memory_hide_path(community, memory)
    post workspace_memory_resource_hide_path(community, reflection)
    ask_to_remove(community, memory.own_parts.first)
    post workspace_memory_comments_path(community, memory), params: { comment: { words: "Hello." } }
  end

  def nothing_changed
    expect([ Flag.count, PersonalHide.count, RemovalRequest.count, Comment.count ]).to eq([ 0, 0, 0, 0 ])
  end

  describe "who may not act" do
    it "refuses someone who isn't a member here" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")

      attempt_all(member_in(lakeside), memory:, community:, reflection:)
      expect(flash[:alert]).to eq(I18n.t("workspaces.not_found"))
      nothing_changed
    end

    it "refuses someone the author blocked" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")

      blocked = member_in(community)
      Block.create!(workspace: community, blocker: author, blocked: blocked)
      Block.create!(workspace: community, blocker: reflection.contributor, blocked: blocked)
      attempt_all(blocked, memory:, community:, reflection:)
      nothing_changed
    end

    it "refuses someone removed for cause, and anyone in a suspended community" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")

      removed = member_in(community)
      community.memberships.find_by!(user: removed).remove_for_cause!(by: member_in(community, :admin), reason: "Harassment.")
      attempt_all(removed, memory:, community:, reflection:)
      nothing_changed

      viewer = member_in(community)
      community.update!(suspended_at: Time.current)
      attempt_all(viewer, memory:, community:, reflection:)
      expect(flash[:alert]).to eq(I18n.t("workspaces.locked_notice"))
      nothing_changed
    end

    it "refuses asking about, hiding or flagging what moderation took out of sight" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")

      viewer = member_in(community)
      admin = member_in(community, :admin)
      # A hide of the whole memory takes its reflection with it.
      Flag.hide_directly!(memory, by: admin, reason: "harassment")

      attempt_all(viewer, memory:, community:, reflection:)

      # The memory itself stays in sight, so another flag on it is still taken; its hidden parts are not.
      expect(Flag.where(flagger: viewer).map(&:flaggable)).to eq([ memory ])
      expect([ PersonalHide.where(memory_resource: reflection).count, RemovalRequest.count, Comment.count ]).to eq([ 0, 0, 0 ])
    end
  end

  describe "what changed after the page was read" do
    it "refuses a comment once the author blocked them, once they hid the memory, or once the community is archived" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)

      viewer = member_in(community)
      sign_in(viewer)
      get workspace_memory_path(community, memory)
      expect(parsed_page.at_css("form[action='#{workspace_memory_comments_path(community, memory)}']")).to be_present

      memory.hide_for!(viewer)
      post workspace_memory_comments_path(community, memory), params: { comment: { words: "After hiding." } }
      memory.show_again_to!(viewer)
      Block.create!(workspace: community, blocker: author, blocked: viewer)
      post workspace_memory_comments_path(community, memory), params: { comment: { words: "After the block." } }
      Block.delete_all
      community.update!(archived_at: Time.current)
      post workspace_memory_comments_path(community, memory), params: { comment: { words: "After archiving." } }

      expect(Comment.count).to eq(0)
    end
  end

  describe "ids that belong to someone else" do
    it "takes off only the person's own hide, never someone else's" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      reflection = memory.add_reflection(by: member_in(community), body: "Theirs.")

      viewer = member_in(community)
      other = member_in(community)
      memory.hide_for!(other)
      reflection.hide_for!(other)
      sign_in(viewer)

      delete workspace_memory_hide_path(community, memory)
      delete workspace_memory_resource_hide_path(community, reflection)

      expect(PersonalHide.where(user: other).count).to eq(2)
    end

    it "lets nobody but the author answer, nor anyone but the requester escalate, someone else's request" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)

      requester = member_in(community)
      request = RemovalRequest.create!(memory_resource: memory.own_parts.first, requester: requester, recipients: "author", reason: "Please.")
      bystander = member_in(community)
      sign_in(bystander)

      post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }
      expect_refused_on_community_page(community)
      request.decide!("kept", by: author)
      post workspace_removal_request_escalation_path(community, request)
      expect_refused_on_community_page(community)

      expect(request.reload).to have_attributes(outcome: "kept", recipients: "author")
    end

    it "never reaches a comment through another memory's address" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)

      elsewhere = community_memory(community, author)
      comment = Comment.create!(commentable: elsewhere, author: member_in(community), body: "Elsewhere.")
      sign_in(author)

      delete workspace_memory_comment_path(community, memory, comment)

      expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
      expect(Comment.exists?(comment.id)).to be(true)
    end
  end

  it "keeps a crafted author-route request on an anonymous memory from its author, and never names who asked" do
    community = lakeside
    author = member_in(community)

    anonymous = community_memory(community, author, anonymous: true)
    requester = member_in(community, user: create(:user, first_name: "Dev", last_name: "Mehta"))
    sign_in(requester)
    post workspace_removal_requests_path(community),
      params: { removal_request: { memory_resource_id: anonymous.own_parts.first.id, recipients: "author", reason: "It names my brother." } }
    request = RemovalRequest.sole
    expect(request.recipients).to eq("admins")

    sign_in(author)
    get home_path
    expect(response.body).not_to include(workspace_removal_request_path(community, request))
    get workspace_memory_path(community, anonymous)
    expect(response.body).not_to include(workspace_removal_request_path(community, request), "Dev Mehta")
    get workspace_removal_request_path(community, request)
    expect_refused_on_community_page(community)
  end
end
