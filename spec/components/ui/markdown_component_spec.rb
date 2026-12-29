# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::MarkdownComponent, type: :component do
  def render_text(text, **options)
    render_inline(described_class.new(text: text, **options))
  end

  it "shows emphasis, lists, quotes and line breaks" do
    render_text("**Bold** and *soft*\nnext\n\n- one\n- two\n\n> said")

    expect(page).to have_css("p > strong", exact_text: "Bold")
    expect(page).to have_css("p > em", exact_text: "soft")
    expect(page).to have_css("p > br")
    expect(page.all("ul > li").map(&:text).map(&:strip)).to eq(%w[one two])
    expect(page).to have_css("blockquote", text: "said")
  end

  it "starts its headings at the level it is given, and never skips one" do
    render_text("# Plan\n\n### Steps", level: 3)

    expect(page).to have_css("h3", exact_text: "Plan")
    expect(page).to have_css("h4", exact_text: "Steps")
  end

  it "shows typed code in a code block with a Copy button" do
    render_text("```rb\nputs 1\n```")

    expect(page).to have_css("[role='group'][aria-label='ruby'] code", text: "puts 1")
    expect(page).to have_button("Copy")
  end

  it "names a table, and says whether a task is done" do
    render_text("| A |\n|---|\n| 1 |\n\n- [x] Print\n- [ ] Send")

    expect(page).to have_css("[role='group'][aria-label='#{I18n.t!("modelrails_ui.markdown.table")}'] th[scope='col']", exact_text: "A")
    expect(page.all("li svg[role='img']").pluck("aria-label"))
      .to eq([ I18n.t!("modelrails_ui.markdown.done"), I18n.t!("modelrails_ui.markdown.not_done") ])
  end

  it "shows typed HTML as text, also when it is marked html_safe" do
    typed = "<script>alert(1)</script> <b onclick='x'>hi</b>"
    render_text(typed.html_safe)

    expect(page).to have_no_css("script, b, [onclick]", visible: :all)
    expect(page).to have_text(typed)
  end

  it "shows an image's description and never loads the image" do
    render_text("![A cat](https://example.com/cat.png)")

    expect(page).to have_no_css("img, [src]", visible: :all)
    expect(page).to have_css("p", exact_text: "A cat")
  end

  it "leaves only the text of a link that could run a script or hides where it goes" do
    render_text("[one](javascript:alert(1)) [two](data:text/html,x) [three](//example.com)")

    expect(page).to have_no_css("a")
    expect(page).to have_css("p", exact_text: "one two three")
  end

  it "tells search engines that a visitor wrote a link to another site" do
    render_text("[out](https://example.com) [in](/posts/1)")

    expect(page.find_link("out")[:rel]).to eq("nofollow ugc noopener")
    expect(page.find_link("in")[:rel]).to be_nil
  end

  it "shows a text over its limits as it was typed" do
    render_text("**a** #{"b" * described_class::MAX_LENGTH}")

    expect(page).to have_no_css("strong")
    expect(page).to have_css("p", text: "**a**")
  end

  it "renders nothing for a blank text" do
    [ nil, "", " \n\t" ].each do |blank|
      expect(render_text(blank).to_html).to be_empty
    end
  end

  it "refuses a heading level that does not exist" do
    expect { described_class.new(text: "a", level: 7) }.to raise_error(ArgumentError, /level: must be 1 to 6/)
  end
end
