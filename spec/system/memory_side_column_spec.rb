require "rails_helper"

RSpec.describe "When and where on a memory's page", type: :system, community_members: true, taking_part: true do
  def carnival_page
    community = lakeside
    author = member_in(community)
    memory = community_memory(community, author).tap { it.update!(title: "Winter Carnival", happened: "1987-24", place: "The pond") }
    sign_in_via_form(member_in(community, preset: "reader"))
    visit workspace_memory_path(community, memory)
  end

  it "is beside the story on a wide screen, and said once" do
    with_viewport(1280, 900) do
      carnival_page

      expect(page).to have_css("[data-memory-side]", text: "The pond")
      expect(page).to have_text("The pond", count: 1)
      expect_aaa_in_both_themes
    end
  end

  it "is under the title on a phone, and said once" do
    with_viewport(390, 844) do
      carnival_page

      expect(page).to have_css("article header", text: "The pond")
      expect(page).to have_text("The pond", count: 1)
      expect_aaa_in_both_themes
    end
  end
end
