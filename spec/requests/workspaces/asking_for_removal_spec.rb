require "rails_helper"

RSpec.describe "Asking for something to be removed", type: :request, community_members: true, taking_part: true do
  it "asks the author, with a reason, and hides it for the requester meanwhile unless they untick that" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    words = memory.own_parts.first
    sign_in(requester)

    get new_workspace_removal_request_path(community, memory_id: memory.id)
    expect(parsed_page.at_css("input[type=radio][value='author']")).to be_present
    expect(parsed_page.at_css("input[type=checkbox][name='removal_request[hide_from_me]']")["checked"]).to be_present
    ask_to_remove(community, words)

    request = RemovalRequest.sole
    expect(request).to have_attributes(requester: requester, memory_resource: words, recipients: "author")
    expect(response).to redirect_to(workspace_removal_request_path(community, request))
    expect(flash[:notice]).to eq(I18n.t("workspaces.removal_requests.create.sent"))
    expect(MemoryResource.visible_to(requester)).not_to include(words)
    expect(MemoryResource.visible_to(member_in(community))).to include(words)
  end

  it "names words that only place a photo by that photo", :photos do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The boathouse", community: community, author: author)
    words = memory.resources.kind_written_reflection.sole
    words.update!(words: %(<action-text-attachment sgid="#{photo_described(memory, "The boathouse").attachable_sgid}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>))
    sign_in(member_in(community))

    get new_workspace_removal_request_path(community, memory_id: memory.id)

    expect(response.body).to include("The words: “The boathouse”")
  end

  it "takes the request only through the allowed fields" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    words = memory.own_parts.first
    sign_in(requester)

    post workspace_removal_requests_path(community), params: { removal_request: {
      memory_resource_id: words.id, recipients: "author", reason: "Please.", requester_id: author.id, outcome: "removed",
      decided_at: Time.current, hid_at: Time.current, due_at: 1.minute.ago, resource_author_id: requester.id } }

    expect(RemovalRequest.sole).to have_attributes(requester: requester, outcome: nil, decided_at: nil, hid_at: nil, resource_author: author)
    expect(RemovalRequest.sole.due_at).to be > 2.days.from_now
  end

  it "sends a request about an anonymous memory to the admins, and never offers the author route" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    anonymous = community_memory(community, author, anonymous: true)
    sign_in(requester)

    get new_workspace_removal_request_path(community, memory_id: anonymous.id)
    expect(parsed_page.at_css("input[type=radio][value='author']")).to be_nil
    expect(parsed_page.text).to include(I18n.t("workspaces.removal_requests.form.anonymous_to_admins"))
    ask_to_remove(community, anonymous.own_parts.first, recipients: "author")

    expect(RemovalRequest.sole.recipients).to eq("admins")
  end

  it "shows the author an anonymous memory's request only once an admin relays it, to read, never who asked" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    anonymous = community_memory(community, author, anonymous: true)
    admin = member_in(community, :admin)
    request = RemovalRequest.create!(memory_resource: anonymous.own_parts.first, requester: requester, recipients: "author", reason: "It names my brother.")
    sign_in(author)

    get home_path
    expect(parsed_page.at_css("a[href='#{workspace_removal_request_path(community, request)}']")).to be_nil
    get workspace_removal_request_path(community, request)
    expect_refused_on_community_page(community)

    request.relay!(by: admin)
    get home_path
    expect(parsed_page.at_css("[data-home-section='needs-you'] a[href='#{workspace_removal_request_path(community, request)}']")).to be_present
    get workspace_memory_path(community, anonymous)
    expect(parsed_page.at_css("a[href='#{workspace_removal_request_path(community, request)}']")).to be_present
    get workspace_removal_request_path(community, request)
    expect(parsed_page.text).to include("It names my brother.", I18n.t("workspaces.removal_requests.show.relayed_answer"))
    expect(parsed_page.text).not_to include("Ben Okafor")
    expect(parsed_page.at_css("form[action='#{workspace_removal_request_answer_path(community, request)}']")).to be_present
  end

  describe "a relayed request, answered by the anonymous author" do
    it "keeps it with a note, handing it back to the admins, who decide; the author never sees who asked" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      anonymous = community_memory(community, author, anonymous: true)
      request = RemovalRequest.create!(memory_resource: anonymous.own_parts.first, requester: requester, recipients: "admins", reason: "It names my brother.")
        .tap { |asked| asked.relay!(by: member_in(community, :admin)) }

      sign_in(author)
      post workspace_removal_request_answer_path(community, request), params: { answer: "kept", note: "It's my own family." }

      expect(flash[:notice]).to eq(I18n.t("workspaces.removal_requests.answers.create.kept_relayed"))
      expect(request.reload).to have_attributes(outcome: nil, recipients: "admins", author_note: "It's my own family.")
      get workspace_removal_request_path(community, request)
      expect(parsed_page.text).to include(I18n.t("workspaces.removal_requests.show.admins_decide"))
      expect(parsed_page.text).not_to include("Ben Okafor")
      expect(parsed_page.at_css("form[action='#{workspace_removal_request_answer_path(community, request)}']")).to be_nil
      get home_path
      expect(parsed_page.at_css("[data-home-section='asked']")).to be_nil
    end

    it "removes it at the author's word, which settles it" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      anonymous = community_memory(community, author, anonymous: true)
      request = RemovalRequest.create!(memory_resource: anonymous.own_parts.first, requester: requester, recipients: "admins", reason: "It names my brother.")
        .tap { |asked| asked.relay!(by: member_in(community, :admin)) }

      sign_in(author)
      post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }

      expect(flash[:notice]).to eq(I18n.t("workspaces.removal_requests.answers.create.removed"))
      expect(request.reload).to have_attributes(outcome: "removed", decided_by: nil)
    end

    it "takes an answer from nobody else" do
      community = lakeside
      author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
      requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
      anonymous = community_memory(community, author, anonymous: true)
      request = RemovalRequest.create!(memory_resource: anonymous.own_parts.first, requester: requester, recipients: "admins", reason: "It names my brother.")
        .tap { |asked| asked.relay!(by: member_in(community, :admin)) }

      [ requester, member_in(community) ].each do |person|
        sign_in(person)
        post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }
        expect_refused_on_community_page(community)
      end

      expect(request.reload.outcome).to be_nil
    end
  end

  it "tells the person asking who will see their reason, on each route" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    sign_in(requester)

    get new_workspace_removal_request_path(community, memory_id: memory.id)

    expect(parsed_page.text).to include(I18n.t("workspaces.removal_requests.new.author_sees"), I18n.t("workspaces.removal_requests.new.admins_see"))
  end

  it "keeps the reason and says what's missing when it is left out" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    sign_in(requester)

    ask_to_remove(community, memory.own_parts.first, reason: "")

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']")).to be_present
    expect(RemovalRequest.count).to eq(0)
  end

  it "lets the author answer: keep with a note, or remove; and never shows them who asked" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    words = memory.own_parts.first
    request = RemovalRequest.create!(memory_resource: words, requester: requester, recipients: "author", reason: "It names my brother.")
    sign_in(author)

    get home_path
    expect(parsed_page.at_css("[data-home-section='asked'] a[href='#{workspace_removal_request_path(community, request)}']")).to be_present
    get workspace_removal_request_path(community, request)
    expect(parsed_page.text).to include("It names my brother.", I18n.l(request.due_at.to_date, format: :long))
    expect(parsed_page.text).not_to include("Ben Okafor")
    post workspace_removal_request_answer_path(community, request), params: { answer: "kept", note: "It's about my own family." }

    expect(request.reload).to have_attributes(outcome: "kept", author_note: "It's about my own family.", decided_by: author)
    expect(flash[:notice]).to eq(I18n.t("workspaces.removal_requests.answers.create.kept"))
  end

  it "removes it when the author says so" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    words = memory.own_parts.first
    request = RemovalRequest.create!(memory_resource: words, requester: requester, recipients: "author", reason: "Please.", hide_from_me: false)
    sign_in(author)

    post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }

    expect(flash[:notice]).to eq(I18n.t("workspaces.removal_requests.answers.create.removed"))
    expect(request.reload.outcome).to eq("removed")
    expect(MemoryResource.visible_to(requester)).not_to include(words)
  end

  it "answers only with keep or remove, and only by the author while it is theirs" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    words = memory.own_parts.first
    request = RemovalRequest.create!(memory_resource: words, requester: requester, recipients: "author", reason: "Please.")

    sign_in(member_in(community))
    post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }
    expect_refused_on_community_page(community)
    sign_in(requester)
    post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }
    expect_refused_on_community_page(community)
    sign_in(author)
    post workspace_removal_request_answer_path(community, request), params: { answer: "changed" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(request.reload.outcome).to be_nil
  end

  it "starts the answer with nothing chosen, and asks for a choice when none is made, keeping the note" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    request = RemovalRequest.create!(memory_resource: memory.own_parts.first, requester: requester, recipients: "author", reason: "Please.")
    sign_in(author)
    get workspace_removal_request_path(community, request)
    expect(parsed_page.css("input[name='answer'][checked]")).to be_empty

    post workspace_removal_request_answer_path(community, request), params: { note: "It's ours too." }

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']").text).to include(I18n.t("activerecord.errors.models.removal_request.attributes.base.answer_missing"))
    expect(parsed_page.at_css("textarea[name='note']").text).to include("It's ours too.")
    expect(request.reload.outcome).to be_nil
  end

  it "shows the requester their request and its outcome, and lets them take a kept one to the admins" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    words = memory.own_parts.first
    request = RemovalRequest.create!(memory_resource: words, requester: requester, recipients: "author", reason: "Please.")
    request.decide!("kept", by: author, note: "Mine to keep.")
    sign_in(requester)

    get home_path
    expect(parsed_page.at_css("[data-home-section='requests']").text).to include(I18n.t("removal_requests.status.kept_by_author"))
    get workspace_removal_request_path(community, request)
    expect(parsed_page.text).not_to include("Mine to keep.")
    post workspace_removal_request_escalation_path(community, request)

    expect(request.reload).to have_attributes(recipients: "admins", outcome: nil)
    expect(flash[:notice]).to eq(I18n.t("workspaces.removal_requests.escalations.create.sent"))
  end

  it "says in words when an unanswered request goes to the admins" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    request = RemovalRequest.create!(memory_resource: memory.own_parts.first, requester: requester, recipients: "author", reason: "Please.")
    sign_in(requester)

    get workspace_removal_request_path(community, request)

    expect(parsed_page.text).to include(I18n.t("removal_requests.status.waiting_for_author", date: I18n.l(request.due_at.to_date, format: :long)))
  end

  it "shows a request only to the person who made it and the author it went to" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    request = RemovalRequest.create!(memory_resource: memory.own_parts.first, requester: requester, recipients: "author", reason: "Please.")
    sign_in(member_in(community))

    get workspace_removal_request_path(community, request)

    expect_refused_on_community_page(community)
    expect(response.body).not_to include("Please.")
  end

  it "refuses asking about your own words" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)

    sign_in(author)

    ask_to_remove(community, memory.own_parts.first)

    expect_refused_on_community_page(community)
    expect(RemovalRequest.count).to eq(0)
  end

  # Answering and escalating re-check under the request's lock; another answer landing first is said plainly.
  it "says so when an answer or an escalation arrives after another one already settled it" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    request = RemovalRequest.create!(memory_resource: memory.own_parts.first, requester: requester, recipients: "author", reason: "Please.")
    sign_in(author)
    post workspace_removal_request_answer_path(community, request), params: { answer: "kept" }
    post workspace_removal_request_answer_path(community, request), params: { answer: "removed" }
    expect(flash[:alert]).to eq(I18n.t("workspaces.removal_requests.answers.create.already"))

    expect(request.reload.outcome).to eq("kept")
    sign_in(requester)
    post workspace_removal_request_escalation_path(community, request)
    post workspace_removal_request_escalation_path(community, request)
    expect(flash[:alert]).to eq(I18n.t("workspaces.removal_requests.escalations.create.already"))
    expect(request.reload.recipients).to eq("admins")
  end

  it "asks the author when a crafted request names some other route" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    memory = community_memory(community, author)
    requester = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))

    sign_in(requester)

    ask_to_remove(community, memory.own_parts.first, recipients: "everyone")

    expect(RemovalRequest.sole.recipients).to eq("author")
  end
end
