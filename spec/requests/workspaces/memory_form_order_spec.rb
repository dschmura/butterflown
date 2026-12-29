require "rails_helper"

RSpec.describe "The form for sharing a memory, without script", type: :request, community_members: true, taking_part: true do
  it "asks who can see it ahead of the details, and names its buttons for what they do whatever is chosen" do
    community = lakeside
    sign_in(member_in(community))

    get new_workspace_memory_path(community)

    form = parsed_page.at_css("#memory-draft-form")
    fields = form.css("input:not([type=hidden]), select, textarea, lexxy-editor").map { |field| field["name"] }.compact
    expect(fields.first).to eq("memory[title]")
    expect(fields.index("memory[visibility]")).to be < fields.index("memory[place]")
    expect(form.at_css("#memory-audience > summary").text).to include(form_text("audience_heading"))
    expect(form.css("input[type=submit], button[type=submit]").map { |button| button["value"].presence || button.text.strip })
      .to include(form_text("save"), form_text("save_draft"))
  end

  it "hides nothing, so every section can be opened" do
    community = lakeside
    sign_in(member_in(community))

    get new_workspace_memory_path(community)

    %w[comment_rule reflect_rule content_warning follows_memory_id visible_to_guests].each do |name|
      field = parsed_page.at_css("#memory-draft-form [name='memory[#{name}]']:not([type=hidden])")
      expect(field).to be_present, name
      expect(field.ancestors.any? { |ancestor| ancestor["hidden"] }).to be(false), name
    end
  end

  it "opens what a memory already has set" do
    community = lakeside
    author = member_in(community)
    upstream = community_memory(community, author)
    memory = following_memory(community, by: author, to: upstream, comment_rule: "author", content_warning: "Grief")
    sign_in(author)

    get edit_workspace_memory_path(community, memory)

    expect(parsed_page.css("[data-memory-row][open]").map { |row| row["data-memory-row"] }).to eq(%w[follows warning replies])
  end
end
