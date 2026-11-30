require "rails_helper"

# The page asks a policy about every reflection and comment it shows; those answers must not cost a query each.
RSpec.describe "The memory page's questions to the database", type: :request, community_members: true, taking_part: true do
  def selects_for(path)
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].lstrip.start_with?("SELECT") && payload[:name] != "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get path }
    count
  end

  it "asks the same number of questions for one reflection and comment as for five" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    memory = community_memory(community, author)
    add = lambda do |count|
      count.times do
        reflection = memory.add_reflection(by: member_in(community), body: "Me too.")
        Comment.create!(commentable: reflection, author: member_in(community), body: "Yes.")
        Comment.create!(commentable: memory, author: member_in(community), body: "Thank you.")
      end
    end
    sign_in(viewer)

    add.call(1)
    get workspace_memory_path(community, memory)
    one = selects_for(workspace_memory_path(community, memory))
    add.call(4)
    five = selects_for(workspace_memory_path(community, memory))

    expect(parsed_page.css("[data-reflection]").size).to eq(5)
    expect(parsed_page.css("[data-actions^='comment-'] summary").size).to eq(10)
    expect(five).to eq(one)
  end
end
