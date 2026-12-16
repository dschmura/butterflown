require "rails_helper"

# A comment's words: the editor's formats and its writer's own files, shown only where the comment is, and the
# files only to people who can see it.
RSpec.describe "A comment's words", :photos, type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  def attachment_of(blob)
    %(<action-text-attachment sgid="#{blob.attachable_sgid}" content-type="#{blob.content_type}"></action-text-attachment>)
  end

  def comment_on(memory, words)
    post workspace_memory_comments_path(memory.workspace, memory), params: { comment: { words: words } }
    Comment.order(:id).last
  end

  it "keeps the editor's formats and the writer's own image, and shows them under the memory" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    cleo = member_in(community)
    image = older_upload(by: cleo)
    sign_in(cleo)

    comment = comment_on(memory, "<p>The <strong>splash</strong>!</p>#{attachment_of(image)}")
    get workspace_memory_path(community, memory)

    shown = parsed_page.at_css("[data-memory-comments]")
    expect(comment.body).to eq("The splash!")
    expect(shown.at_css("strong").text).to eq("splash")
    expect(shown.at_css("img")["src"]).to eq(workspace_word_file_path(community, image.signed_id))
  end

  it "refuses a file the writer didn't upload, and words too long once their formatting is set aside" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    cleo = member_in(community)
    sign_in(cleo)

    comment_on(memory, "<p>Look.</p>#{attachment_of(older_upload(by: member_in(community)))}")
    refused_file = response.status
    comment_on(memory, "<p><strong>#{'a' * 2001}</strong></p>")

    expect([ refused_file, response.status ]).to eq([ 422, 422 ])
    expect(Comment.count).to eq(0)
  end

  it "serves a comment's file to people who can see the comment, and not once it is hidden" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    cleo = member_in(community)
    ben = member_in(community)
    image = older_upload(by: cleo)
    sign_in(cleo)
    comment = comment_on(memory, "<p>Look.</p>#{attachment_of(image)}")

    sign_in(ben)
    get workspace_word_file_path(community, image.signed_id)
    seen = response.status
    comment.hide!
    get workspace_word_file_path(community, image.signed_id)

    expect([ seen, response.status ]).to eq([ 200, 404 ])
  end

  it "serves a hidden comment's file to an admin handling the flag on it" do
    community = lakeside
    pat = person_in(community, "Pat", "Lind", :admin)
    sam = person_in(community, "Sam", "Hale", :admin)
    memory = community_memory(community, member_in(community))
    cleo = member_in(community)
    image = older_upload(by: cleo)
    sign_in(cleo)
    comment = comment_on(memory, "<p>Look.</p>#{attachment_of(image)}")
    flag_on(comment, by: member_in(community)).hide_now!(by: sam)

    sign_in(pat)
    get workspace_word_file_path(community, image.signed_id)

    expect(response).to have_http_status(:ok)
  end

  it "lets the files go with the comment" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    cleo = member_in(community)
    image = older_upload(by: cleo)
    sign_in(cleo)
    comment = comment_on(memory, "<p>Look.</p>#{attachment_of(image)}")

    perform_enqueued_jobs { comment.destroy! }

    expect(ActiveStorage::Blob.exists?(image.id)).to be(false)
  end

  it "holds the writer's own upload, and serves it to people who can see the comment, and not once it is hidden" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    cleo = member_in(community)
    file = uploaded_into(community, by: cleo)
    sign_in(cleo)
    comment = comment_on(memory, words_with(file))
    finish_preparing(file)

    sign_in(member_in(community))
    get served_path(file)
    seen = response.status
    comment.hide!
    get served_path(file)

    expect(file.holder).to eq(comment)
    expect([ seen, response.status ]).to eq([ 200, 404 ])
  end
end
