require "rails_helper"

RSpec.describe "Reflecting on a memory", :photos, type: :request, community_members: true, taking_part: true do
  def reflection_form(words, photo: {})
    { reflection: { own_resources_attributes: { "0" => { kind: "written_reflection", words: words }, "1" => { kind: "photo", **photo } } } }
  end

  it "lets a member reflect with words and a photo, credited by name even on an anonymous memory" do
    community = lakeside
    author = member_in(community)

    anonymous = community_memory(community, author, anonymous: true)
    writer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
    sign_in(writer)

    get new_workspace_memory_reflection_path(community, anonymous)
    expect(response).to have_http_status(:ok)
    expect(parsed_page.at_css("lexxy-editor[name='reflection[own_resources_attributes][0][words]'][preset='memory']")).to be_present
    expect(parsed_page.at_css("input[type=checkbox][name*='anonymous']")).to be_nil
    post workspace_memory_reflection_path(community, anonymous),
      params: reflection_form("I steered.", photo: { photo: jpeg_upload, alt_text: "The cox's seat" })

    expect(response).to redirect_to(workspace_memory_path(community, anonymous))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.reflections.create.saved"))
    words = anonymous.resources.find_by(contributor: writer, kind: "written_reflection")
    expect(words.credit.name).to eq("Ben Okafor")
    get workspace_memory_path(community, anonymous)
    expect(parsed_page.at_css("[data-reflection='#{words.id}']").text).to include("Ben Okafor", "I steered.")
    expect(parsed_page.at_css("[data-reflection='#{words.id}'] img[alt=\"The cox's seat\"]")).to be_present
  end

  it "keeps what was typed and names the problem when the words are missing" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    sign_in(member_in(community))

    post workspace_memory_reflection_path(community, memory), params: reflection_form("", photo: { alt_text: "The boathouse" })

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']")).to be_present
    expect(parsed_page.at_css("input[name='reflection[own_resources_attributes][1][alt_text]']")["value"]).to eq("The boathouse")
  end

  it "offers reflecting only where the policy allows, and refuses a crafted request" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    reader = member_in(community, preset: "reader")
    closed = community_memory(community, author, reflect_rule: "author")

    sign_in(author)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("a[href='#{new_workspace_memory_reflection_path(community, memory)}']")).to be_nil

    sign_in(member_in(community))
    get workspace_memory_path(community, closed)
    expect(parsed_page.at_css("a[href='#{new_workspace_memory_reflection_path(community, closed)}']")).to be_nil
    post workspace_memory_reflection_path(community, closed), params: reflection_form("Sneaking in.")
    expect_refused_on_community_page(community)

    sign_in(reader)
    post workspace_memory_reflection_path(community, memory), params: reflection_form("Sneaking in.")
    expect_refused_on_community_page(community)
    expect(memory.resources.where.not(contributor: author)).to be_empty
  end

  it "takes nothing in an archived community" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community)
    memory
    community.update!(archived_at: Time.current)
    sign_in(writer)

    post workspace_memory_reflection_path(community, memory), params: reflection_form("Too late.")

    expect(memory.resources.where(contributor: writer)).to be_empty
  end

  it "lets the writer change their words and remove a photo, and nobody else" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community)
    words = memory.add_reflection(by: writer, body: "Mine.")
    photo = photo_on(memory, by: writer)
    sign_in(writer)

    get edit_workspace_memory_reflection_path(community, memory)
    expect(response).to have_http_status(:ok)
    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: {
      "0" => { id: words.id, words: "Mine, better.", kind: "photo" }, "1" => { id: photo.id, _destroy: "1" } } } }

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.reflections.update.saved"))
    expect(words.reload).to have_attributes(body: "Mine, better.", kind: "written_reflection")
    expect(MemoryResource.exists?(photo.id)).to be(false)

    sign_in(author)
    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: {
      "0" => { id: words.id, words: "The author's version." } } } }
    expect(words.reload.body).to eq("Mine, better.")
  end

  it "refuses changes while moderation holds the reflection, and still lets the writer delete it" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community)
    words = memory.add_reflection(by: writer, body: "Mine.")
    words.hide!
    sign_in(writer)

    get edit_workspace_memory_reflection_path(community, memory)
    expect(flash[:alert]).to eq(I18n.t("workspaces.memories.reflections.held"))
    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: {
      "0" => { id: words.id, words: "Rewritten." } } } }
    expect(words.reload.body).to eq("Mine.")

    delete workspace_memory_reflection_path(community, memory)
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.reflections.destroy.deleted"))
    expect(MemoryResource.exists?(words.id)).to be(false)
  end

  it "deletes the writer's reflection and only theirs" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community)
    other = memory.add_reflection(by: member_in(community), body: "Someone else's.")
    memory.add_reflection(by: writer, body: "Mine.")
    sign_in(writer)

    delete workspace_memory_reflection_path(community, memory)

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(memory.resources.where(contributor: writer)).to be_empty
    expect(other.reload).to be_persisted
  end
end
