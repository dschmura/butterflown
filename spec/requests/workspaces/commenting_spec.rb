require "rails_helper"

RSpec.describe "Commenting", type: :request, community_members: true, taking_part: true do
  # Bodies are encrypted, so a comment is found by reading them.
  def comment_saying(words) = Comment.all.find { |comment| comment.body == words }

  it "comments under a memory and under a reflection, and shows each where it was left" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community)
    reflection = memory.add_reflection(by: writer, body: "I steered.")
    commenter = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))
    sign_in(commenter)

    post workspace_memory_comments_path(community, memory), params: { comment: { words: "Cool memory." } }
    expect(response).to redirect_to(workspace_memory_path(community, memory, anchor: "comment-#{Comment.sole.id}"))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.comments.create.posted"))
    post workspace_memory_comments_path(community, memory), params: { comment: { words: "Who was cox?", reflection_id: reflection.id } }

    expect(comment_saying("Cool memory.")).to have_attributes(commentable: memory, author: commenter)
    expect(comment_saying("Who was cox?")).to have_attributes(commentable: reflection, memory: memory)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("[data-memory-comments]").text).to include("Cleo Park", "Cool memory.")
    expect(parsed_page.at_css("[data-reflection='#{reflection.id}']").text).to include("Who was cox?")
  end

  it "never takes a reflection from another memory, or someone else's name" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    other_memory = community_memory(community, author)
    elsewhere = other_memory.add_reflection(by: member_in(community), body: "Elsewhere.")
    sign_in(member_in(community))

    post workspace_memory_comments_path(community, memory), params: { comment: { words: "Wrong place.", reflection_id: elsewhere.id } }
    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
    post workspace_memory_comments_path(community, memory), params: { comment: { words: "As her.", author_id: author.id } }

    expect(comment_saying("As her.").author).not_to eq(author)
    expect(comment_saying("Wrong place.")).to be_nil
  end

  it "leaves comments out of what someone remembers until there is one, with one way to reply" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    reflection = memory.add_reflection(by: person_in(community, "Dev", "Mehta"), body: "I steered.")
    theirs = -> { parsed_page.at_css("[data-reflection='#{reflection.id}']") }
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)
    expect(theirs.call.css("h4")).to be_empty
    expect(theirs.call.css("summary").map { it.text.strip }.grep(/Reply/)).to eq([ "Reply to Dev Mehta" ])
    expect(parsed_page.css("[data-actions] a").map { it.text.squish }.grep(/\AComment/)).to be_empty

    Comment.create!(commentable: reflection, author: memory.author, body: "Yes.")
    get workspace_memory_path(community, memory)
    expect(theirs.call.at_css("h4").text).to eq(I18n.t("workspaces.memories.reflection_comments"))
  end

  it "names every repeated action after its item, the visible words first" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community, user: create(:user, first_name: "Dev", last_name: "Mehta"))
    reflection = memory.add_reflection(by: writer, body: "I steered.")
    Comment.create!(commentable: reflection, author: author, body: "Yes.")
    Comment.create!(commentable: memory, author: writer, body: "Thanks.")
    sign_in(member_in(community))

    get workspace_memory_path(community, memory)

    date = I18n.l(reflection.created_at.to_date, format: :long)
    names = parsed_page.css("[data-actions] summary, [data-actions] a, [data-actions] button").map { |node| node.text.squish }
    expect(names.select { |name| name.start_with?(I18n.t("workspaces.memories.actions.more")) }.uniq.size)
      .to eq(parsed_page.css("[data-actions] summary").size)
    expect(names).to include("#{I18n.t('workspaces.memories.actions.mention')} in what Dev Mehta remembers, from #{date}")
    expect(names.group_by(&:itself).values.map(&:size)).to all(eq(1))
  end

  it "keeps the words and says what's missing when a comment is empty" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    sign_in(member_in(community))

    post workspace_memory_comments_path(community, memory), params: { comment: { words: " " } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.at_css("[data-slot='error-summary']")).to be_present
  end

  it "shows the composer only where the comment rule and the preset allow" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    closed = community_memory(community, author, comment_rule: "author")
    reader = member_in(community, preset: "reader")

    sign_in(member_in(community))
    get workspace_memory_path(community, closed)
    expect(parsed_page.at_css("form[action='#{workspace_memory_comments_path(community, closed)}']")).to be_nil
    post workspace_memory_comments_path(community, closed), params: { comment: { words: "Sneaking in." } }
    expect_refused_on_community_page(community)

    sign_in(author)
    get workspace_memory_path(community, closed)
    expect(parsed_page.at_css("form[action='#{workspace_memory_comments_path(community, closed)}']")).to be_present

    sign_in(reader)
    get workspace_memory_path(community, memory)
    expect(parsed_page.at_css("form[action='#{workspace_memory_comments_path(community, memory)}']")).to be_nil
    expect(parsed_page.at_css("a[href='#comment-on-memory']")).to be_nil
    expect(comment_saying("Sneaking in.")).to be_nil
  end

  it "lets its writer change their words, and nobody else" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    commenter = member_in(community)
    comment = Comment.create!(commentable: memory, author: commenter, body: "Cool memory.")

    sign_in(author)
    patch workspace_memory_comment_path(community, memory, comment), params: { comment: { words: "Changed by the author." } }
    expect_refused_on_community_page(community)
    sign_in(commenter)
    patch workspace_memory_comment_path(community, memory, comment), params: { comment: { words: "A very cool memory." } }

    expect(response).to redirect_to(workspace_memory_path(community, memory, anchor: "comment-#{comment.id}"))
    expect(flash[:notice]).to eq(I18n.t("workspaces.memories.comments.update.saved"))
    expect(comment.reload.body).to eq("A very cool memory.")
  end

  it "lets the writer, the memory's author and the reflection's writer take a comment down, and nobody else" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    writer = member_in(community)
    reflection = memory.add_reflection(by: writer, body: "I steered.")
    commenter = member_in(community)
    bystander = member_in(community)
    comments = Array.new(4) { Comment.create!(commentable: reflection, author: commenter, body: "Hm.") }

    sign_in(bystander)
    get edit_workspace_memory_comment_path(community, memory, comments[0])
    expect_refused_on_community_page(community)
    delete workspace_memory_comment_path(community, memory, comments[0])
    expect_refused_on_community_page(community)

    [ commenter, author, writer ].zip(comments).each do |person, comment|
      sign_in(person)
      get edit_workspace_memory_comment_path(community, memory, comment)
      expect(response).to have_http_status(:ok)
      delete workspace_memory_comment_path(community, memory, comment)
      expect(flash[:notice]).to eq(I18n.t("workspaces.memories.comments.destroy.taken_down"))
    end

    expect(Comment.where(id: comments.map(&:id))).to eq([ comments[3] ])
  end

  it "offers the author a take-down page that reads the comment and changes none of it" do
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author)

    commenter = member_in(community)
    comment = Comment.create!(commentable: memory, author: commenter, body: "Hm.")
    sign_in(author)

    get edit_workspace_memory_comment_path(community, memory, comment)

    expect(parsed_page.at_css("textarea")).to be_nil
    expect(parsed_page.text).to include("Hm.")
    expect(parsed_page.at_css("form[action='#{workspace_memory_comment_path(community, memory, comment)}'] input[name='_method'][value='delete']")).to be_present
  end
end
