require "rails_helper"

# Tags on a video, a recording or a PDF: its Tags page, and its tags under it on the memory. /docs/developer/tags
RSpec.describe "Tags on a file", :word_files, type: :request, community_members: true, taking_part: true do
  def memory_with_files(community, author, *captions)
    files = captions.map { |caption| file_part(uploaded_into(community, by: author), **{ caption: caption }.compact) }
    community.post_memory(author: author, visibility: "community", resources: files).tap(&:save!)
  end

  it "has a page for its tags, which goes by its caption, or its number until it has one" do
    community = lakeside
    viewer = member_in(community)
    memory = memory_with_files(community, member_in(community), "The letter", nil)
    letter, unnamed = memory.resources.order(:id).to_a
    sign_in(viewer)

    headings = [ letter, unnamed ].map do |file|
      get workspace_memory_tags_path(community, memory, part: file.id)
      parsed_page.at_css("[data-tags-on='#{file.id}'] h2").text
    end
    post workspace_memory_tags_path(community, memory), params: { tagging: { on: letter.id, name: "Letters" } }

    expect(headings.first).to eq(I18n.t("workspaces.memories.tags.target.file", description: "The letter"))
    expect(headings.last).to include("2")
    expect(letter.tags.map(&:name)).to eq([ "Letters" ])
  end
end
