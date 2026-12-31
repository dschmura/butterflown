require "rails_helper"

# Files the memory form sends beside the words, each as a part holding that one file. See /docs/developer/screens.
RSpec.describe "Files on the memory form", :photos, type: :request, community_members: true, taking_part: true do
  def send_memory(community, *parts, memory: nil, **attrs)
    words = { kind: "written_reflection", words: "<p>The dock.</p>" } unless memory
    params = { memory: { visibility: "community", person_ids: [ "" ], **attrs, own_resources_attributes: [ words, *parts ].compact.each_with_index.to_h { |part, n| [ n.to_s, part ] } } }
    memory ? patch(workspace_memory_path(community, memory), params: params) : post(workspace_memories_path(community), params: params)
  end

  def memory_with_files(community, author, *files)
    community.post_memory(author: author, visibility: "community", resources: [ { kind: "written_reflection", body: "The dock." }, *files.map { |file| file_part(file) } ])
      .tap(&:save!).tap { files.each { |file| finish_preparing(file) } }
  end

  def files_of(memory) = memory.resources.kind_file.order(:id).to_a

  it "keeps each file as a part of its own, under the memory's content warning" do
    community = lakeside
    ana = member_in(community)
    dock, pier = Array.new(2) { uploaded_into(community, by: ana) }
    sign_in(ana)

    send_memory(community, file_part(dock, caption: "The dock in June"), file_part(pier), content_warning: "Hospital")

    parts = files_of(Memory.unscoped.sole)
    expect(parts.map { |part| part.word_file_descriptions.values.sole[:caption] }).to eq([ "The dock in June", nil ])
    expect(parts.map(&:content_warning)).to eq([ "Hospital", "Hospital" ])
    expect([ dock, pier ].map { |file| file.reload.holder }).to eq(parts)
  end

  it "keeps a memory that is only a file" do
    community = lakeside
    ana = member_in(community)
    sign_in(ana)

    post workspace_memories_path(community), params: { memory: { visibility: "community", person_ids: [ "" ],
      own_resources_attributes: { "0" => { kind: "written_reflection", words: "" }, "1" => file_part(uploaded_into(community, by: ana)) } } }

    expect(Memory.unscoped.sole.resources.map(&:kind)).to eq([ "file" ])
  end

  it "adds one to a saved memory, says something else of another and takes a third off, all in one save" do
    community = lakeside
    ana = member_in(community)
    kept, gone, added = Array.new(3) { uploaded_into(community, by: ana) }
    memory = memory_with_files(community, ana, kept, gone)
    first, second = files_of(memory)
    sign_in(ana)

    send_memory(community, { id: first.id, words: file_node(kept, caption: "The dock") }, { id: second.id, _destroy: "1" }, file_part(added), memory: memory)

    expect(response).to redirect_to(workspace_memory_path(community, memory))
    expect(files_of(memory).map { |part| part.word_file_descriptions.keys.sole }).to eq([ kept.id, added.id ])
    expect(first.reload.word_file_descriptions.values.sole[:caption]).to eq("The dock")
    expect(StoredFile.exists?(gone.id)).to be(false)
  end

  it "shows each saved file on the form, with its caption, to send back as it is" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with_files(community, ana, *Array.new(2) { uploaded_into(community, by: ana) })
    files_of(memory).first.update!(words: file_node(StoredFile.first, caption: "The dock"))
    sign_in(ana)

    get edit_workspace_memory_path(community, memory)
    shown = parsed_page.css("[data-memory-files] [data-memory-file]")
    sent = shown.map do |file|
      words = file.at_css("[data-file-words]")
      { id: parsed_page.at_css("input[name='#{words["name"].sub("[words]", "[id]")}']")["value"], words: words["value"] }
    end
    send_memory(community, *sent, memory: memory)

    expect(shown.map { |file| file.at_css("[data-file-caption]")["value"] }).to eq([ "The dock", nil ])
    expect(shown.map { |file| file.at_css("legend").text }).to eq([ "File 1: A picture", "File 2: A picture" ])
    expect(files_of(memory).map { |part| part.word_file_descriptions.values.sole[:caption] }).to eq([ "The dock", nil ])
  end

  it "gives a new file back when the save is refused, and says on it why it can't be kept" do
    community = lakeside
    ana = member_in(community)
    mine, theirs = uploaded_into(community, by: ana), uploaded_into(community, by: member_in(community))
    sign_in(ana)

    send_memory(community, file_part(mine, caption: "The dock"), file_part(theirs))

    shown = parsed_page.css("[data-memory-files] [data-memory-file]")
    field = shown.last.at_css("[data-file-caption]")
    expect(shown.map { |file| file.at_css("[data-file-words]")["value"].to_s.include?("sgid") }).to eq([ true, false ])
    expect(shown.first.at_css("[data-file-caption]")["value"]).to eq("The dock")
    expect(field["aria-invalid"]).to eq("true")
    expect(parsed_page.css("[role=alert] a, [data-slot=error-summary] a").map { |link| link["href"] }).to include("##{field["id"]}")
  end

  it "keeps files sent with a reflection, shows them on its form, and takes one off" do
    community = lakeside
    ben = member_in(community)
    memory = memory_with_files(community, member_in(community))
    written = { kind: "written_reflection", words: "<p>I was there.</p>" }
    parts = Array.new(2) { |n| file_part(uploaded_into(community, by: ben), caption: "Page #{n + 1}") }
    sign_in(ben)

    post workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: { "0" => written, "1" => parts.first, "2" => parts.last } } }
    first, second = files_of(memory)
    get edit_workspace_memory_reflection_path(community, memory)
    shown = parsed_page.css("[data-memory-files] [data-file-caption]").map { |caption| caption["value"] }
    patch workspace_memory_reflection_path(community, memory), params: { reflection: { own_resources_attributes: { "1" => { id: first.id, _destroy: "1" } } } }

    expect(shown).to eq([ "Page 1", "Page 2" ])
    expect(files_of(memory)).to eq([ second ])
    expect(second.contributor).to eq(ben)
  end

  it "keeps nothing of a file that is someone else's, or of writing sent as a file" do
    community = lakeside
    ana = member_in(community)
    theirs = uploaded_into(community, by: member_in(community))
    sign_in(ana)

    answers = [ file_part(theirs), { kind: "file", words: "<p>Not a file.</p>" } ].map do |part|
      send_memory(community, part)
      response.status
    end

    expect(answers).to eq([ 422, 422 ])
    expect(Memory.unscoped.count).to eq(0)
  end
end
