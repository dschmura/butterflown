require "rails_helper"

# config/initializers/filter_parameter_logging.rb feeds two surfaces at once:
# request-log parameter filtering and ActiveRecord's `filter_attributes`
# (Rails mirrors `config.filter_parameters` into it at boot). `#inspect` is
# the emergent behavior of that mirror, so it is what these examples assert —
# a personal-data attribute that prints in a console or an error report
# prints in the logs too.
RSpec.describe "personal-data parameters are filtered" do
  it "filters a user's name" do
    output = User.new(first_name: "Ada", last_name: "Lovelace").inspect

    expect(output).to include('first_name: [FILTERED]', 'last_name: [FILTERED]')
  end

  it "filters what a member writes into a memory, however deep the form nests it" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    posted = { "memory" => { "visibility" => "only_me", "content_warning" => "Grief", "person_ids" => [ "7" ],
      "own_resources_attributes" => { "0" => { "kind" => "written_reflection", "words" => "<p>The night it happened.</p>" },
                                       "1" => { "alt_text" => "Ana at the door", "taken_on" => "1998", "place" => "Birch House" } } } }

    memory = filter.filter(posted)["memory"]

    expect(memory.slice("content_warning", "person_ids").values).to all(eq("[FILTERED]"))
    expect(memory["own_resources_attributes"]["0"]).to eq("kind" => "written_reflection", "words" => "[FILTERED]")
    expect(memory["own_resources_attributes"]["1"].values).to all(eq("[FILTERED]"))
    expect(memory["visibility"]).to eq("only_me")
  end

  it "filters what joining asks for: who is invited and why, the years someone was there, the admins' welcome" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    sent = { "invitation" => { "invitee_name" => "Cleo Hart", "note" => "You rowed with us.", "role_id" => "3" },
             "profile" => { "arrived_year" => "1994", "left_year" => "1997", "arrived_year_approximate" => "1" },
             "workspace" => { "welcome" => "Pull up a chair.", "invitation_message" => "%{inviter} saved you a seat." } }

    filtered = filter.filter(sent)

    expect(filtered["invitation"]).to eq("invitee_name" => "[FILTERED]", "note" => "[FILTERED]", "role_id" => "3")
    expect(filtered["profile"].slice("arrived_year", "left_year").values).to all(eq("[FILTERED]"))
    expect(filtered["workspace"].values).to all(eq("[FILTERED]"))
  end

  it "filters what an author or reporter writes to the admins" do
    expect(RemovalRequest.new(author_note: "My own front door").inspect).to include("author_note: [FILTERED]")
    expect(ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter("note" => "Followed me home"))
      .to eq("note" => "[FILTERED]")
  end

  it "filters what a member writes when they take part: a reason, a note, a comment, a reflection" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    sent = { "removal_request" => { "recipients" => "author", "reason" => "It names my brother.", "hide_from_me" => "1" },
             "flag" => { "flaggable_type" => "Comment", "reason" => "It mocks a teacher." },
             "answer" => "kept", "note" => "It's about my own family.",
             "comment" => { "body" => "Cool memory." },
             "reflection" => { "own_resources_attributes" => { "0" => { "words" => "<p>I steered.</p>", "kind" => "written_reflection" } } } }

    filtered = filter.filter(sent)

    # Named in the initializer itself: encryption adds an encrypted attribute only once its model loads, which a
    # request's parameters can be logged before. So the initializer alone, into an empty list, must filter them.
    initializer = Rails.root.join("config/initializers/filter_parameter_logging.rb")
    own = Struct.new(:filter_parameters).new([])
    allow(Rails).to receive(:application).and_return(Struct.new(:config).new(own))
    load initializer
    expect(ActiveSupport::ParameterFilter.new(own.filter_parameters).filter("reason" => "x", "note" => "y", "body" => "z", "words" => "w").values)
      .to all(eq("[FILTERED]"))

    expect([ filtered["removal_request"]["reason"], filtered["flag"]["reason"], filtered["note"], filtered["comment"]["body"],
             filtered["reflection"]["own_resources_attributes"]["0"]["words"] ]).to all(eq("[FILTERED]"))
    expect(filtered["removal_request"]["recipients"]).to eq("author")
    expect(filtered["answer"]).to eq("kept")
    expect(Flag.new(reason: "Unkind.").inspect).to include("reason: [FILTERED]")
  end

  it "filters a direct upload's file name" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter("blob" => { "filename" => "jane-doe-biopsy.jpg", "byte_size" => 12 })).to eq("blob" => { "filename" => "[FILTERED]", "byte_size" => 12 })
  end

  it "filters a document's text and a pasted address, and no name that only contains those words" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter("document" => { "body" => "<p>Private</p>" }, "address" => "https://vimeo.com/1/abc", "body_class" => "wide"))
      .to eq("document" => { "body" => "[FILTERED]" }, "address" => "[FILTERED]", "body_class" => "wide")
  end

  it "filters an invitation's name and note, and no other note" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter("invitation" => { "invitee_name" => "Cleo Hart", "note" => "We met.", "role_id" => "3" }, "notes_count" => 2))
      .to eq("invitation" => { "invitee_name" => "[FILTERED]", "note" => "[FILTERED]", "role_id" => "3" }, "notes_count" => 2)
  end
end
