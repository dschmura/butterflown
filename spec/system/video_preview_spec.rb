require "rails_helper"

# The still, name and length come from the writer's own copy, before the server has any. See /docs/developer/files-in-documents.
RSpec.describe "Seeing which video was picked", type: :system, community_members: true, taking_part: true do
  def writing
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
  end

  def uploaded(name) = find("lexxy-editor figure.attachment:not(:has(progress))", text: name, wait: 10)

  def still_width(figure) = figure.find("img[data-video-still]").evaluate_script("this.naturalWidth")

  it "shows a still, the name and the length once it is in the words" do
    writing

    add_video clip("concert.webm")

    figure = uploaded("concert.webm")
    expect(figure).to have_text("0:02")
    expect(still_width(figure)).to be_positive
    expect(figure).to have_text(I18n.t("stored_files.editor.add_caption"))
    expect_aaa_in_both_themes
  end

  it "keeps each video's own name when two are added" do
    writing

    add_video clip("concert.webm")
    add_video clip("encore.webm")

    expect(still_width(uploaded("concert.webm"))).to be_positive
    expect(still_width(uploaded("encore.webm"))).to be_positive
  end

  it "keeps the still when the video is deleted and brought back" do
    writing
    add_video clip("concert.webm")
    uploaded("concert.webm").find("img[data-video-still]").click

    find("lexxy-editor [contenteditable='true']").send_keys(:backspace)
    expect(page).to have_no_css("lexxy-editor figure.attachment")
    find("lexxy-editor [contenteditable='true']").send_keys([ (RUBY_PLATFORM.include?("darwin") ? :meta : :control), "z" ])

    expect(still_width(uploaded("concert.webm"))).to be_positive
  end

  it "puts a caption in place of the offer to add one" do
    writing
    add_video clip("concert.webm")

    uploaded("concert.webm").find("figcaption").click
    find("textarea.lexxy-caption-editor").send_keys("The spring concert", :enter)

    expect(uploaded("concert.webm")).to have_css("figcaption", exact_text: "The spring concert")
  end

  it "names one the browser can't play, with its size and no still" do
    writing
    path = File.join(Dir.mktmpdir, "phone.webm").tap { File.binwrite(it, "\x1A\x45\xDF\xA3".b + ("x" * 2048)) }

    add_video path

    figure = uploaded("phone.webm")
    expect(figure).to have_css(".attachment__icon")
    expect(figure).to have_no_css("img")
    expect(figure).to have_text(/KB/i)
  end

  it "leaves the file's name out of what is saved" do
    writing
    add_video clip("concert.webm")
    uploaded("concert.webm")

    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("h1", wait: 10)
    expect(page).to have_no_text("concert.webm")
    expect(MemoryResource.last.words.body.to_html).not_to include("concert")
  end
end
