require "rails_helper"

# A link pasted in the editor becomes an embed, and a reader opens its player in place.
RSpec.describe "An embed in a document", type: :system do
  def paste(address)
    find("lexxy-editor [contenteditable='true']").click
    page.execute_script(<<~JS, address)
      const data = new DataTransfer()
      data.setData("text/plain", arguments[0])
      document.activeElement.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
    JS
  end

  def document_with_an_embed
    project = create(:project)
    resource = create(:resource, project:, created_by: project.created_by, resourceable: create(:document))
    embed = create(:embed, title: "A talk", creator: project.created_by, workspace: project.workspace)
    resource.resourceable.write(%(<p><action-text-attachment sgid="#{embed.attachable_sgid}"></action-text-attachment></p>), by: project.created_by, workspace: project.workspace)
    sign_in_via_cookie(project.created_by)
    yield embed.reload if block_given?
    visit workspace_project_resource_path(project.workspace, project, resource)
  end

  def asked_of_providers = page.driver.browser.network.traffic.filter_map { it.request&.url }.grep(/youtube|ytimg|vimeo|soundcloud/)

  it "takes the place of a pasted YouTube link, says so, and is saved" do
    project = create(:project)
    sign_in_via_cookie(project.created_by)
    visit new_workspace_project_resource_path(project.workspace, project)
    fill_in I18n.t("workspaces.projects.resources.new.title_label"), with: "Talks"

    paste("https://youtu.be/dQw4w9WgXcQ")

    expect(page).to have_css("lexxy-editor .embed", text: "YouTube: https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    expect(page).to have_css("[data-embed-links-target='status']", text: "The YouTube link is now a player.", visible: :all)
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.projects.resources.new.submit")
    expect(page).to have_css(".embed", text: I18n.t("embeds.unnamed", provider: "YouTube"))
    expect(Embed.sole.holder).to eq(Resource.sole.resourceable)
  end

  it "leaves a link the app refuses, or another site's, as it was pasted" do
    project = create(:project)
    sign_in_via_cookie(project.created_by)
    visit new_workspace_project_resource_path(project.workspace, project)

    [ "https://example.com/page", "https://www.youtube.com/about" ].each do |address|
      find("lexxy-editor [contenteditable='true']").send_keys(" See ")
      paste(address)
    end

    expect(page).to have_css("lexxy-editor a[href='https://example.com/page']")
    expect(page).to have_css("lexxy-editor a[href='https://www.youtube.com/about']")
    expect(page).to have_no_css("lexxy-editor .embed")
  end

  it "asks nothing of the provider until a reader opens it, then puts the player in its place with the focus" do
    document_with_an_embed
    expect(page).to have_css("a.embed__open", text: "A talk")
    expect(asked_of_providers).to be_empty
    expect_aaa_in_both_themes
    page.driver.browser.network.blocklist = [ /youtube/ ]

    page.execute_script("document.querySelector('a.embed__open').focus()")
    page.driver.browser.keyboard.type(:enter)

    expect(page).to have_css(".embed iframe[src='https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ']")
    expect(page).to have_no_css("a.embed__open")
    expect(page.evaluate_script("document.activeElement.tagName")).to eq("IFRAME")
    expect(page.evaluate_script("document.querySelector('.embed iframe').getBoundingClientRect().height")).to be > 200
  end

  it "draws its thumbnail across the whole card" do
    document_with_an_embed do |embed|
      embed.replace_thumbnail!(upload: file_fixture("stored_files/gps.jpg").open, uploader: nil).then { it.process(it.revision) }
    end

    expect(page).to have_css("a.embed__open img")
    widths = page.evaluate_script("[ '.embed', '.embed a', '.embed img' ].map((found) => document.querySelector(found).clientWidth)")
    expect(widths.uniq.size).to eq(1)
    expect(widths.first).to be > 400
    expect(page.evaluate_script("document.querySelector('.embed img').clientHeight")).to be_within(2).of(widths.first * 9 / 16)
    expect_aaa_in_both_themes
  end

  it "keeps an open player when the page refreshes itself" do
    document_with_an_embed
    page.driver.browser.network.blocklist = [ /youtube/ ]
    click_link "A talk"
    expect(page).to have_css(".embed iframe")
    page.execute_script("document.querySelector('.embed iframe').dataset.kept = 'yes'; document.addEventListener('turbo:morph', () => document.body.dataset.morphed = 'yes', { once: true })")

    page.execute_script("Turbo.session.refresh(document.baseURI)")

    expect(page).to have_css("body[data-morphed='yes']")
    expect(page).to have_css(".embed iframe[data-kept='yes']")
  end
end
