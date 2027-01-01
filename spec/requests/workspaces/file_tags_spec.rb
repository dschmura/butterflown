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

  it "shows its tags under it on the memory, with Tags for it, in the writing or after it" do
    community = lakeside
    author = member_in(community)
    memory = memory_with_files(community, author, "The letter", "The reply")
    files = memory.resources.order(:id).to_a
    files.each { |file| file.tag_with("Letters", by: author) }
    marker = %(<action-text-attachment sgid="#{files.first.attachable_sgid}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>)
    memory.resources.create!(contributor: author, kind: "written_reflection", words: "<p>They wrote.</p>#{marker}")
    sign_in(author)

    get workspace_memory_path(community, memory)

    [ "The letter", "The reply" ].zip(files) do |caption, file|
      lists = parsed_page.css("[data-memory-tags][aria-label='#{I18n.t('workspaces.memories.tag_list.on_file', description: caption)}']")
      expect(lists.map { |list| list.at_css("a").text.squish }).to eq([ "Letters #{I18n.t('workspaces.memories.tag_list.leads_to')}" ])
      expect(parsed_page.css("[data-actions='file-#{file.id}'] a").map { |link| link["href"] }).to eq([ workspace_memory_tags_path(community, memory, part: file.id) ])
    end
  end
end
