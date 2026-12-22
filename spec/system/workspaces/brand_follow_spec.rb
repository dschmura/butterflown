require "rails_helper"

RSpec.describe "A workspace with no hue of its own", type: :system do
  def visit_workspace_with(primary_color)
    owner = create(:user)
    workspace = create(:workspace, primary_color: primary_color)
    create(:membership, :owner, user: owner, workspace: workspace)
    sign_in_via_cookie(owner)
    visit workspace_path(workspace)
    expect(page).to have_css("main#main-content")
  end

  def interactive_color_of(selector)
    page.evaluate_script("getComputedStyle(document.querySelector('#{selector}')).getPropertyValue('--color-interactive').trim()")
  end

  it "passes axe AAA in both themes and carries no workspace override on <main>" do
    visit_workspace_with(nil)

    expect(page).to have_no_css("main[data-workspace-branded]")
    expect(page).to have_no_css("main[style*='--ws-primary']")
    axe_options = { runOnly: { type: "tag", values: [ "wcag2aaa" ] } }
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations: #{axe_violations_in_both_themes(axe_options).join("\n")}"
  end

  it "resolves the interactive color exactly as pages outside a workspace do" do
    visit_workspace_with(nil)

    expect(interactive_color_of("main")).to eq(interactive_color_of("html")).and(be_present)
  end

  it "keeps a chosen hue on <main>" do
    visit_workspace_with(300)

    light = Workspace::Accent.for(300).light.join(" ")
    expect(page).to have_css("main[data-workspace-branded][style*='oklch(#{light})']")
  end

  it "keeps a link AAA on a hovered members row in both themes" do
    owner = create(:user)
    workspace = create(:workspace, primary_color: nil, max_members: 50)
    add_member(workspace, role: :owner, user: owner)
    add_member(workspace, user: create(:user, first_name: "Bob", last_name: "Baker"))
    sign_in_via_cookie(owner)
    visit workspace_members_path(workspace)
    find("tr", text: "Bob Baker").hover

    axe_options = { runOnly: { type: "tag", values: [ "wcag2aaa" ] } }
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations: #{axe_violations_in_both_themes(axe_options).join("\n")}"
  end
end
