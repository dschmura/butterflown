require "rails_helper"

# Tags on a photo: its Tags page, adding one, and the photo's tags under it on the memory. /docs/developer/tags
RSpec.describe "Tags on a photo", :photos, type: :request, community_members: true, taking_part: true do
  def photo_memory(community, author)
    community_memory(community, author, body: "The dock in June.").tap do |memory|
      photo_on(memory, by: author, alt_text: "Two canoes at the dock")
    end
  end

  def photo_of(memory) = memory.resources.find(&:kind_photo?)

  it "adds a tag to a photo from the photo's own Tags page" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = photo_memory(community, author)
    photo = photo_of(memory)
    sign_in(viewer)

    get workspace_memory_tags_path(community, memory, part: photo.id)
    heading = parsed_page.at_css("[data-tags-on='#{photo.id}'] h2").text.squish
    post workspace_memory_tags_path(community, memory), params: { tagging: { on: photo.id, name: "Boathouse" } }

    expect(heading).to eq(I18n.t("workspaces.memories.tags.target.photo", description: "Two canoes at the dock"))
    expect(response).to redirect_to(workspace_memory_tags_path(community, memory, part: photo.id))
    expect(photo.tags.map(&:name)).to eq([ "Boathouse" ])
  end

  it "shows a photo's tags under it on the memory, with Tags for it, named for the photo" do
    community = lakeside
    author = member_in(community)
    memory = photo_memory(community, author)
    photo = photo_of(memory)
    photo.tag_with("Boathouse", by: author)
    sign_in(author)

    get workspace_memory_path(community, memory)

    list = parsed_page.at_css("[data-memory-tags][aria-label='#{I18n.t('workspaces.memories.tag_list.on_photo', description: 'Two canoes at the dock')}']")
    expect(list.css("a").map { |link| link.text.squish }).to eq([ "Boathouse #{I18n.t('workspaces.memories.tag_list.leads_to')}" ])
    expect(parsed_page.at_css("[data-actions='photo-#{photo.id}'] a")["href"]).to eq(workspace_memory_tags_path(community, memory, part: photo.id))
  end

  it "tags the author's own words as the memory, never as a part of their own" do
    community = lakeside
    author = member_in(community)
    memory = photo_memory(community, author)
    words = memory.resources.find(&:kind_written_reflection?)
    sign_in(author)

    get workspace_memory_tags_path(community, memory, part: words.id)

    expect(parsed_page.css("[data-tags-on]").map { |section| section["data-tags-on"] }).to eq([ "memory" ])
  end

  it "doesn't take a photo on another memory as a part of this one's page" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = community_memory(community, author)
    hidden = photo_of(photo_memory(community, author))
    sign_in(viewer)

    get workspace_memory_tags_path(community, memory, part: hidden.id)

    expect(parsed_page.css("[data-tags-on]").map { |section| section["data-tags-on"] }).to eq([ "memory" ])
  end

  it "opens from a photo with that photo chosen and shown, so its tag doesn't land on the memory" do
    community = lakeside
    author = member_in(community)
    memory = photo_memory(community, author)
    photo = photo_of(memory)
    sign_in(author)

    get workspace_memory_tags_path(community, memory, part: photo.id)

    expect(parsed_page.at_css("input[name='tagging[on]'][checked]")["value"]).to eq(photo.id.to_s)
    expect(parsed_page.at_css("[data-tags-on='#{photo.id}'] img")["src"]).to eq(memory_photo_path(photo, size: "small"))
  end

  it "keeps a photo with a content warning out of sight on its Tags page" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)
    photo = photo_on(memory, by: author, content_warning: "Flooding")
    sign_in(author)

    get workspace_memory_tags_path(community, memory, part: photo.id)

    expect(parsed_page.css("[data-tags-on] img")).to be_empty
  end

  it "tells photos not described yet apart by number" do
    community = lakeside
    author = member_in(community)
    memory = private_memory(community, author)
    photo_on(memory, by: author)
    second = photo_on(memory, by: author, alt_text: nil)
    sign_in(author)

    get workspace_memory_tags_path(community, memory, part: second.id)
    heading = parsed_page.at_css("[data-tags-on='#{second.id}'] h2").text.squish
    get workspace_memory_path(community, memory)

    expect(heading).to eq(I18n.t("memories.photo_numbered", number: 2))
    expect(parsed_page.css("[data-photo-grid] button img").map { |image| image["alt"] })
      .to eq([ "The cast on stage, bowing", I18n.t("memories.photo_numbered_undescribed", number: 2) ])
  end

  it "shows the memory's photos on its own Tags page, each leading to that photo's tags" do
    community = lakeside
    author = member_in(community)
    memory = photo_memory(community, author)
    photo_on(memory, by: author, alt_text: "The storm", content_warning: "Flooding")
    photo = photo_of(memory)
    sign_in(member_in(community))

    get workspace_memory_tags_path(community, memory)

    links = parsed_page.css("[data-tags-on='memory'] a:has(img)")
    expect(links.map { |link| link["href"] }).to eq([ workspace_memory_tags_path(community, memory, part: photo.id) ])
    expect(links.first["aria-label"]).to eq(I18n.t("workspaces.memories.tag_list.on_photo", description: "Two canoes at the dock"))
    expect(parsed_page.text).to include(I18n.t("workspaces.memories.tags.index.whole_memory"))
  end

  it "shows no photo of someone the viewer blocked, on the memory's Tags page or the photo's own" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = photo_memory(community, author)
    photo = photo_of(memory)
    Block.create!(blocker: viewer, blocked: author, workspace: community)
    sign_in(viewer)

    pictures = [ nil, photo.id ].map do |part|
      get workspace_memory_tags_path(community, memory, part: part)
      expect(response).to have_http_status(:ok)
      parsed_page.css("[data-tags-on] img").size
    end

    expect(pictures).to eq([ 0, 0 ])
  end
end
