require "rails_helper"

# The admins' moderation queue: what one admin has to handle in one community, read through Moderation::Queue, so
# it routes exactly as the model does. /docs/developer/moderation
RSpec.describe "The moderation queue", type: :request, community_members: true, taking_part: true do
  def items_listed(kind) = parsed_page.css("[data-queue='#{kind}'] [data-queue-item]").map { |item| item["data-queue-item"].to_i }

  it "lists the open removal requests, flags and block reports routed to the admin, each linking to its page" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    sam
    request = RemovalRequest.create!(memory_resource: memory.resources.first, requester: ben, recipients: "admins", reason: "It names my brother.")
    flag = Flag.create!(flaggable: memory, flagger: ben, reason: "It mocks a teacher by name.")
    report = Block.create!(workspace: community, blocker: ben, blocked: ana).report!(reason: "harassment")
    sign_in(pat)

    get workspace_moderation_path(community)

    expect(response).to have_http_status(:ok)
    expect(items_listed("removal_requests")).to eq([ request.id ])
    expect(items_listed("flags")).to eq([ flag.id ])
    expect(items_listed("block_reports")).to eq([ report.id ])
    links = parsed_page.css("[data-queue-item] a").map { |link| link["href"] }
    expect(links).to include(workspace_moderation_removal_request_path(community, request),
      workspace_moderation_flag_path(community, flag), workspace_moderation_block_report_path(community, report))
  end

  it "leaves out a request sent only to the author, and anything already answered" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    sam
    RemovalRequest.create!(memory_resource: memory.resources.first, requester: ben, recipients: "author", reason: "Please.")
    Flag.create!(flaggable: memory, flagger: ben, reason: "x").resolve!("kept", by: sam)
    sign_in(pat)

    get workspace_moderation_path(community)

    expect(items_listed("removal_requests")).to be_empty
    expect(items_listed("flags")).to be_empty
    expect(parsed_page.at_css("[data-queue-empty]")).to be_present
  end

  it "words the 3-day clock in the link's description: due, due today, then overdue, the oldest first" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")
    memory = community_memory(community, ana, body: "The regatta, the year it rained.")

    sam
    request = RemovalRequest.create!(memory_resource: memory.resources.first, requester: ben, recipients: "admins", reason: "x")
    newer = travel_to(1.day.from_now) do
      RemovalRequest.create!(memory_resource: memory.resources.first, requester: person_in(community, "Cleo", "Marsh"), recipients: "admins", reason: "x")
    end
    sign_in(pat)
    clock = lambda do |at|
      travel_to(at) { get workspace_moderation_path(community) }
      item = parsed_page.at_css("[data-queue-item='#{request.id}']")
      expect(item.at_css('a')['aria-describedby']).to eq(item.at_css('[data-clock]')['id'])
      item.at_css("[data-clock]").text.squish
    end

    expect(clock.(request.created_at + 1.minute)).to eq(I18n.t("workspaces.moderations.show.clock.due", count: 3))
    expect(clock.(request.due_at - 1.minute)).to eq(I18n.t("workspaces.moderations.show.clock.today"))
    expect(clock.(request.due_at + 1.hour)).to eq(I18n.t("workspaces.moderations.show.clock.overdue", count: 1))
    expect(items_listed("removal_requests")).to eq([ request.id, newer.id ])
    expect(parsed_page.at_css("#queue-requests").text.squish).to eq(I18n.t("workspaces.moderations.show.requests.heading", count: 2))
  end

  it "shows an item about what the admin wrote, saying they can't act on it, and never who raised it" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ben = person_in(community, "Ben", "Okafor")

    sam
    own = community_memory(community, pat, body: "My own year.")
    flag = Flag.create!(flaggable: own, flagger: ben, reason: "x")
    sign_in(pat)

    get workspace_moderation_path(community)

    item = parsed_page.at_css("[data-queue-item='#{flag.id}']")
    expect(item.at_css("[data-not-yours]").text.squish).to eq(I18n.t("workspaces.moderations.show.about_you"))
    expect(item.text).not_to include("Ben")
  end

  it "never shows an admin a block report about them" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ben = person_in(community, "Ben", "Okafor")

    sam
    Block.create!(workspace: community, blocker: ben, blocked: pat).report!(reason: "harassment")
    sign_in(pat)

    get workspace_moderation_path(community)

    expect(items_listed("block_reports")).to be_empty
  end

  it "says how many members block someone from three up, never who" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    sam
    blockers = [ ben, person_in(community, "Cleo", "Marsh"), person_in(community, "Dev", "Shah") ]
    blockers.each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: ana) }
    sign_in(pat)

    get workspace_moderation_path(community)

    signal = parsed_page.at_css("[data-queue='block_signals'] [data-signal]")
    expect(signal.text.squish).to include(I18n.t("workspaces.moderations.show.signal", name: "Ana Ruiz", count: 3))
    expect(signal.text).not_to include("Ben", "Cleo", "Dev")
    expect(signal.at_css("a")["href"]).to eq(workspace_member_record_path(community, membership_of(ana, community)))
  end

  it "shows the other admins' reveals with who, when and why, never whose memory it was" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    ana = person_in(community, "Ana", "Ruiz")
    ben = person_in(community, "Ben", "Okafor")

    anonymous = community_memory(community, ana, body: "What happened in the boathouse.", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: ben, reason: "It accuses someone.")
    anonymous.reveal_author_to!(sam, reason: "To ask them to take the name out.", through: flag)
    sign_in(pat)

    get workspace_moderation_path(community)

    reveal = parsed_page.at_css("[data-queue='reveals'] [data-reveal]")
    expect(reveal.text.squish).to include("Sam Hale", "To ask them to take the name out.")
    expect(reveal.text).not_to include("Ana")
  end

  it "answers a member, a guest and someone from another community as the app refuses anything they can't do" do
    community = lakeside
    person_in(community, "Sam", "Hale", :admin)
    ben = person_in(community, "Ben", "Okafor")

    guest = member_in(community, :viewer)
    outsider = member_in(create(:workspace), :admin)
    answers = [ ben, guest ].map do |person|
      sign_in(person)
      answer_of(workspace_moderation_path(community))
    end
    expect(answers.uniq).to eq([ [ 302, workspace_url(community.slug), I18n.t("errors.not_authorized") ] ])

    sign_in(outsider)
    get workspace_moderation_path(community)
    expect(response).to redirect_to(workspaces_path)
  end

  it "reads the same number of queries for a few items as for many" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)

    sam
    make = lambda do |count|
      Array.new(count) do |n|
        author = person_in(community, "Writer#{n}", "Lane")
        written = community_memory(community, author, body: "Year #{n}.")
        flagger = person_in(community, "Flagger#{n}", "Lane")
        Flag.create!(flaggable: written, flagger: flagger, reason: "x")
        RemovalRequest.create!(memory_resource: written.resources.first, requester: flagger, recipients: "admins", reason: "x")
        Block.create!(workspace: community, blocker: flagger, blocked: author).report!(reason: "other")
        Flag.hide_directly!(community_memory(community, author, body: "Year #{n}, again."), by: sam, reason: "x")
      end
    end
    sign_in(pat)

    make.(1)
    few = selects_for(workspace_moderation_path(community))
    make.(4)
    many = selects_for(workspace_moderation_path(community))

    expect(many).to eq(few)
  end
end
