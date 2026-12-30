require "rails_helper"

RSpec.describe "The form for sharing a memory, without script", type: :request, community_members: true, taking_part: true do
  it "asks for the title first, and names its buttons for what they do whatever is chosen" do
    community = lakeside
    sign_in(member_in(community))

    get new_workspace_memory_path(community)

    form = parsed_page.at_css("#memory-draft-form")
    fields = form.css("input:not([type=hidden]), select, textarea, lexxy-editor").map { |field| field["name"] }.compact
    expect(fields.first).to eq("memory[title]")
    expect(form.at_css("[data-save-bar] #memory-audience").text).to include(form_text("audience_heading"))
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

  it "stands its dialogs' fields on the form" do
    community = lakeside
    sign_in(member_in(community))

    get new_workspace_memory_path(community)

    parsed_page.css("#memory-draft-form [data-controller=modal]").each do |row|
      expect(row["class"]).to include("noscript:[&_dialog]:block")
      expect(row.at_css("dialog input:not([type=hidden])")).to be_present
    end
  end
end
