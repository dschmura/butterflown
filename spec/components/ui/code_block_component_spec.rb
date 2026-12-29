# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::CodeBlockComponent, type: :component do
  def render_code(code = "puts 1", **options)
    render_inline(described_class.new(code: code, **options))
  end

  def region = page.find("[role='group'][tabindex='0']")

  it "shows the code as it was written" do
    render_code("def a\n\n  \tputs 1\nend\n")

    expect(page.find("pre > code").native.text).to eq("def a\n\n  \tputs 1\nend\n")
  end

  it "shows markup as text, also when it is marked html_safe" do
    render_code("<b onclick='x'>hi</b>".html_safe, title: "<i>a</i>".html_safe)

    expect(page).to have_no_css("b, i")
    expect(page).to have_css("code", exact_text: "<b onclick='x'>hi</b>")
    expect(page).to have_css("[data-slot='code-block-title']", exact_text: "<i>a</i>")
  end

  it "colors a language Rouge knows" do
    render_code("def a = 1", language: "ruby")

    expect(page).to have_css("code span.font-semibold", exact_text: "def")
  end

  it "shows a language nobody knows without colors" do
    render_code("def a = 1", language: "klingon")

    expect(page).to have_css("code", exact_text: "def a = 1")
    expect(page).to have_no_css("code span")
  end

  it "is named by its title, then its language, then the word for code" do
    names = [ { title: "routes.rb", language: "ruby" }, { language: "ruby" }, {} ].map do |options|
      render_code(**options)
      region["aria-label"]
    end

    expect(names).to eq([ "routes.rb", "ruby", I18n.t!("modelrails_ui.code_block.label") ])
  end

  it "copies the exact code, and a form around it does not send it" do
    render_code("\n<a>\tb\r\nend\n")

    source = page.find("input[data-copy-target='source']", visible: :all)
    expect(source.native["value"]).to eq("\n<a>\tb\r\nend\n")
    expect(source[:name]).to be_nil
  end

  it "has no button when it is turned off or there is nothing to copy" do
    render_code(copyable: false)
    expect(page).to have_no_css("button, [data-controller]")

    render_code("")
    expect(page).to have_no_css("button, [data-controller]")
  end

  it "refuses nil and says what to pass" do
    expect { render_code(nil) }.to raise_error(ArgumentError, /code: can't be nil/)
  end
end
