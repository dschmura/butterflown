# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::TreeComponent, type: :component do
  def render_handbook(**options)
    render_inline(described_class.new(label: "Handbook", **options)) do |tree|
      tree.with_item(label: "Guides") do |guides|
        guides.with_item(label: "Install", href: "/install")
        guides.with_item(label: "Deploy") { |deploy| deploy.with_item(label: "Backups") }
      end
      tree.with_item(label: "Contact", href: "/contact", "aria-current": "page")
      nil
    end
  end

  def row(label) = page.find("[role='treeitem']", exact_text: label)

  def place(label) = %w[aria-level aria-posinset aria-setsize].map { |name| row(label)[name].to_i }

  it "is a named tree whose items say their level, position and how many are beside them" do
    render_handbook

    expect(page).to have_css("ul[role='tree'][aria-label='Handbook']")
    expect(place("Contact")).to eq([ 1, 2, 2 ])
    expect(place("Deploy")).to eq([ 2, 2, 2 ])
    expect(place("Backups")).to eq([ 3, 1, 1 ])
  end

  it "sends every item open, and marks the ones its script closes" do
    render_handbook

    expect(page.all("[aria-expanded='true']").map(&:text)).to eq(%w[Guides Deploy])
    expect(page).to have_css("ul[role='group'][data-start='closed']", count: 2)
    expect(page).to have_no_css("[hidden]", visible: :all)
  end

  it "makes an item with an address a link, which can be the current page" do
    render_handbook

    expect(page).to have_css("a[role='treeitem'][href='/contact'][aria-current='page']", exact_text: "Contact")
    expect(page).to have_css("span[role='treeitem']", exact_text: "Guides")
  end

  it "starts open around the current page when the item around it is a link" do
    render_inline(described_class.new(label: "Handbook")) do |tree|
      tree.with_item(label: "Guides", href: "/guides") { |guides| guides.with_item(label: "Install", "aria-current": "page") }
      nil
    end

    expect(page).to have_css("ul[role='group']", text: "Install")
    expect(page).to have_no_css("[data-start='closed']")
  end

  it "gives items the same ids every time, so a page refresh finds them again" do
    ids = Array.new(2) do
      render_handbook
      page.all("[role='treeitem']").pluck(:id)
    end

    expect(ids.first.uniq.size).to eq(5)
    expect(ids.last).to eq(ids.first)
  end

  it "refuses a blank label, on the tree and on an item" do
    expect { described_class.new(label: " ") }.to raise_error(ArgumentError, /label: can't be blank/)
    expect { described_class::ItemComponent.new(label: "") }.to raise_error(ArgumentError, /item label: can't be blank/)
  end
end
