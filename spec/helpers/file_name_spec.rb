require "rails_helper"

RSpec.describe MentionsHelper, "naming a file that is a part of its own", :photos, type: :helper, community_members: true, taking_part: true, word_files: true do
  def files_of_a_memory(*nodes)
    community = lakeside
    ana = member_in(community)
    parts = nodes.map { |node| { kind: "file", words: file_node(uploaded_into(community, by: ana), **node) } }
    community.post_memory(author: ana, visibility: "community", resources: parts).tap(&:save!).resources.order(:id).to_a
  end

  it "says what it is and what its writer said of it, wherever a part is named" do
    described, captioned = files_of_a_memory({ alt: "The old gate", caption: "In June" }, { caption: "The letter home" })

    names = [ helper.part_heading(described), helper.mentioned_part(described, hidden: false), helper.removal_request_part_label(described) ]

    expect(names.uniq).to eq([ "A picture: The old gate" ])
    expect(helper.part_heading(captioned)).to eq("A picture: The letter home")
  end

  it "tells files nothing is said of apart by number" do
    names = files_of_a_memory({}, {}).map { |part| helper.removal_request_part_label(part) }

    expect(names).to eq([ "File 1: A picture", "File 2: A picture" ])
  end

  it "names nothing of a file someone hid for themselves" do
    file, = files_of_a_memory({ alt: "The old gate" })

    expect(helper.mentioned_part(file, hidden: true)).to eq(I18n.t("mentions.part.hidden"))
  end
end
