# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::MetadataListComponent, type: :component do
  it "pairs each label with its value, whatever kind of value it is" do
    render_inline(described_class.new) do |list|
      list.with_item(label: "Seats") { 0 }
      list.with_item(label: "Closed on") { Date.new(2026, 3, 4) }
    end

    expect(page.all("dl > div > dt").map(&:text)).to eq([ "Seats", "Closed on" ])
    expect(page.all("dl > div > dt + dd").map(&:text)).to eq([ "0", "2026-03-04" ])
  end

  it "shows an empty value as a dash that is read out as a word" do
    render_inline(described_class.new) { |list| list.with_item(label: "Closed on") }

    expect(page).to have_css("dd > span[aria-hidden='true']", exact_text: "—")
    expect(page).to have_css("dd > span.sr-only", exact_text: I18n.t!("modelrails_ui.metadata_list.none"))
  end

  it "stays in one column on a phone, however many it has on a wide screen" do
    render_inline(described_class.new(columns: 3)) { |list| list.with_item(label: "Seats") { 12 } }

    expect(page).to have_css("dl.grid-cols-1.lg\\:grid-cols-3")
  end

  it "gives every label the same width when aligned, so the values line up" do
    render_inline(described_class.new(layout: :aligned)) do |list|
      list.with_item(label: "Owner") { "Robin Example" }
      list.with_item(label: "Last updated") { "4 March 2026" }
    end

    expect(page).to have_css("dl > div.flex-wrap > dt.w-32.shrink-0 + dd.grow", count: 2)
  end

  it "refuses an unknown layout and a list with no items" do
    expect { described_class.new(layout: :sideways) }.to raise_error(ArgumentError, /layout:/)
    expect { render_inline(described_class.new) }.to raise_error(ArgumentError, /at least one item/)
  end
end
