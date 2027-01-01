require "rails_helper"

RSpec.describe "A memory's title, when and where", type: :request, community_members: true, taking_part: true do
  def form(**memory)
    { memory: { visibility: "community", person_ids: [ "" ], **memory,
                own_resources_attributes: { "0" => { kind: "written_reflection", words: "<p>Out on the ice.</p>" } } } }
  end

  def card = parsed_page.at_css("[data-memory-card]")

  def newest_in(community) = community.memories.order(:id).last

  describe "the form" do
    it "asks for them, all optional, with when and where in place" do
      community = lakeside
      sign_in(member_in(community))

      get new_workspace_memory_path(community)

      expect(parsed_page.at_css("label[for=memory_title]").text.strip).to eq(form_text("title_label"))
      expect(parsed_page.css("[data-memory-row]").map { |row| row["data-memory-row"] }).to eq(%w[who tags more])
      expect(parsed_page.css("[name='memory[moment_attributes][part]'] optgroup").map { |group| group["label"] }).to eq([ form_text("when.seasons"), form_text("when.months") ])
      expect(parsed_page.at_css("#memory_place")).to be_present
    end

    it "saves them, and shows them again to be changed" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(title: "Winter Carnival", place: "The pond",
        moment_attributes: { year: "1987", part: "winter", day: "", around: "1" })
      get edit_workspace_memory_path(community, newest_in(community))

      expect(newest_in(community)).to have_attributes(title: "Winter Carnival", happened: "1987-24~", place: "The pond")
      expect(parsed_page.at_css("#memory_title")["value"]).to eq("Winter Carnival")
      expect(parsed_page.at_css("#memory_moment_attributes_part option[selected]")["value"]).to eq("winter")
      expect(parsed_page.at_css("#memory_moment_attributes_year")["value"]).to eq("1987")
      expect(parsed_page.at_css("#memory_moment_attributes_around")["checked"]).to be_present
    end

    it "needs neither: a memory without them saves as before" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(title: "", place: "", moment_attributes: { year: "", part: "", day: "", around: "0" })

      expect(response).to redirect_to(workspace_memory_path(community, newest_in(community)))
      expect(newest_in(community)).to have_attributes(title: nil, happened: nil, place: nil)
    end

    it "gives back a year it can't take, says why beside it, and leads there from the summary" do
      community = lakeside
      sign_in(member_in(community))

      post workspace_memories_path(community), params: form(moment_attributes: { year: "87", part: "2", day: "14" })

      expect(response).to have_http_status(:unprocessable_content)
      expect(parsed_page.at_css("#memory_moment_error").text).to eq("Year needs four digits, like 1987")
      expect(parsed_page.at_css("#memory_moment_attributes_day")["value"]).to eq("14")
      expect(parsed_page.at_css("#memory_moment_attributes_year").to_h).to include("value" => "87", "aria-invalid" => "true")
      expect(parsed_page.css("a[href='#memory_moment_attributes_year']").map(&:text)).to eq([ "Year needs four digits, like 1987" ])
    end

    it "leaves the date alone when a form from before the month and season were one choice is sent" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author, happened: "1987-02-14")
      sign_in(author)

      patch workspace_memory_path(community, memory), params: form(title: "The pond", moment_attributes: { precision: "day", day: "1987-02-14", year: "" })

      expect(memory.reload).to have_attributes(title: "The pond", happened: "1987-02-14")
    end

    it "keeps what is typed out of the log" do
      filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
      sent = { "memory" => { "title" => "Winter Carnival", "place" => "The pond", "moment_attributes" => { "year" => "1987" }, "tag_others" => "crew" },
               "project" => { "title" => "Reunion" }, "q" => "Ana Ruiz" }

      expect(filter.filter(sent)).to eq("memory" => { "title" => "[FILTERED]", "place" => "[FILTERED]", "moment_attributes" => "[FILTERED]", "tag_others" => "[FILTERED]" },
        "project" => { "title" => "Reunion" }, "q" => "[FILTERED]")
    end
  end

  describe "the page and the card" do
    it "lead with the title, still say whose it is, and give when and where" do
      community = lakeside
      memory = carnival(community, person_in(community, "Ana", "Ruiz"))
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(parsed_page.at_css("h1").text.strip).to eq("Winter Carnival")
      expect(parsed_page.title).to start_with("Winter Carnival")
      expect(parsed_page.at_css("article header").text).to include(I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
      expect(parsed_page.at_css("[data-memory-when-where]").text.squish).to include("Winter 1987").and include("The pond")

      get workspace_path(community)

      expect(card.at_css("h3").text.strip).to start_with("Winter Carnival")
      expect(card.text).to include("Ana Ruiz")
      expect(card.at_css("[data-memory-when-where]").text.squish).to include("Winter 1987").and include("The pond")
    end

    it "read as they did for a memory with none" do
      community = lakeside
      memory = community_memory(community, person_in(community, "Ana", "Ruiz"))
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(parsed_page.at_css("h1").text.strip).to eq(I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
      expect(parsed_page.at_css("[data-memory-when-where]")).to be_nil

      get workspace_path(community)

      expect(card.at_css("h3").text.strip).to start_with("Ana Ruiz")
      expect(card.at_css("[data-memory-when-where]")).to be_nil
    end

    it "keep them behind a content warning, like the words" do
      community = lakeside
      memory = carnival(community, member_in(community), content_warning: "Grief")
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)

      expect(parsed_page.at_css("details[data-content-warning]").text).to include("Winter Carnival").and include("The pond")
      parsed_page.css("details[data-content-warning]").remove
      expect(response.parsed_body.title).not_to include("Winter Carnival")
      expect(parsed_page.at_css("h1").text).not_to include("Winter Carnival")

      get workspace_path(community)

      expect(card.text).not_to include("Winter Carnival")
      expect(card.text).not_to include("The pond")
    end

    it "keep them behind the fold for someone who blocked the author" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      memory = carnival(community, author)
      Block.create!(workspace: community, blocker: viewer, blocked: author)
      sign_in(viewer)

      get workspace_memory_path(community, memory)

      expect(parsed_page.at_css("h1").text).not_to include("Winter Carnival")
      expect(parsed_page.title).not_to include("Winter Carnival")
      expect(parsed_page.at_css("[data-memory-body] details").text).to include("Winter Carnival")
    end

    it "say nothing of them once moderation hides the author's words" do
      community = lakeside
      memory = carnival(community, member_in(community))
      memory.resources.first.hide!
      sign_in(member_in(community))

      get workspace_memory_path(community, memory)
      page = response.body
      get workspace_path(community)

      expect([ page, response.body ]).to all(satisfy { |body| body.exclude?("Winter Carnival") && body.exclude?("The pond") })
    end
  end

  describe "where a memory is named" do
    it "goes by its title on Your memories and when choosing what a memory follows" do
      community = lakeside
      author = member_in(community)
      memory = carnival(community, author)
      sign_in(author)

      get home_path
      expect(parsed_page.at_css("[data-home-memory='#{memory.id}']").text).to include("Winter Carnival")

      get new_workspace_memory_path(community)
      expect(parsed_page.at_css("#memory_follows_memory_id option[value='#{memory.id}']").text).to include("Winter Carnival")
    end

    it "goes with its author when they leave, on their page and in their download" do
      community = lakeside
      author = member_in(community)
      carnival(community, author)
      community.memberships.find_by(user: author).leave!
      sign_in(author)

      pages = [ exit_path(community), exit_download_path(community) ].map { |path| get(path) && response.body }

      expect(pages).to all(include("Winter Carnival").and(include("Winter 1987")).and(include("The pond")))
    end

    it "is there for the admins when the memory is flagged" do
      community = lakeside
      memory = carnival(community, member_in(community))
      flag = Flag.create!(flaggable: memory, flagger: member_in(community), reason: "It mocks a teacher by name.")
      sign_in(member_in(community, :admin))

      get workspace_moderation_flag_path(community, flag)

      expect(parsed_page.at_css("[data-item-subject]").text).to include("Winter Carnival").and include("The pond")
    end
  end

  it "starts with the year it was asked for from, unless that isn't one or is still to come" do
    community = lakeside
    sign_in(member_in(community))
    started_with = lambda do |year|
      get new_workspace_memory_path(community, year: year)
      expect(response).to have_http_status(:ok)
      expect(parsed_page.css("#memory_moment_error")).to be_empty
      parsed_page.at_css("input[name='memory[moment_attributes][year]']")["value"].presence
    end

    expect(started_with.call("1994")).to eq("1994")
    [ "94", "1990s", (Date.current.year + 2).to_s, [ "1994" ], "" ].each { |year| expect(started_with.call(year)).to be_nil }
  end

  it "leads from its date to that year on the timeline, for whoever may see the date" do
    community = lakeside
    memory = carnival(community, member_in(community))
    viewer = member_in(community)
    year = "a[href^='#{workspace_timeline_path(community, year: 1987)}']"
    sign_in(viewer)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("[data-memory-side] #{year}").text).to eq(I18n.t("workspaces.memories.side.on_timeline", year: 1987))

    memory.resources.first.hide_for!(viewer)
    photo_on(memory, by: memory.author)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css(year)).to be_nil
  end
end
