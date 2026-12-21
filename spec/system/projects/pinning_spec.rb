require "rails_helper"

RSpec.describe "Pinning a project", type: :system do
  def member_with_two_projects
    member = create(:user)
    first = create(:project, created_by: member, name: "Alpha Board")
    create(:project, workspace: first.workspace, created_by: member, name: "Zulu Board")
    [ member, first.workspace ]
  end

  def project_names = all("[data-test='project-card'] [data-test='project-name']").map(&:text)

  it "moves a pinned project to the top of the list, and unpinning moves it back" do
    member, workspace = member_with_two_projects
    sign_in_via_cookie(member)

    visit workspace_projects_path(workspace)
    expect(page).to have_button("Pin Zulu Board", exact: true)
    click_button "Pin Zulu Board"

    expect(page).to have_button("Pin Zulu Board", exact: true) { |button| button["aria-pressed"] == "true" }
    expect(project_names).to eq([ "Zulu Board", "Alpha Board" ])
    expect_aaa_in_both_themes

    click_button "Pin Zulu Board"
    expect(page).to have_button("Pin Zulu Board", exact: true) { |button| button["aria-pressed"] == "false" }
    expect(project_names).to eq([ "Alpha Board", "Zulu Board" ])
  end

  it "offers no pin on a project the viewer does not belong to" do
    member, workspace = member_with_two_projects
    owner = create(:membership, :owner, workspace: workspace).user
    sign_in_via_cookie(owner)

    visit workspace_projects_path(workspace)

    expect(page).to have_text("Zulu Board")
    expect(page).to have_no_button(text: /Pin/)
  end
end
