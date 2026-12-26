# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::ToolbarComponent, type: :component do
  def render_toolbar(**options)
    render_inline(described_class.new(label: "Formatting", **options)) do
      '<button type="button">Bold</button><button type="button">Italic</button>'.html_safe
    end
  end

  it "is a named toolbar around your own controls" do
    render_toolbar

    expect(page).to have_css("[role='toolbar'][aria-label='Formatting'][aria-orientation='horizontal']")
    expect(page.all("[role='toolbar'] button").map(&:text)).to eq(%w[Bold Italic])
  end

  it "says when it is a column" do
    render_toolbar(orientation: :vertical)

    expect(page).to have_css("[role='toolbar'][aria-orientation='vertical'].flex-col")
  end

  it "leaves every control in the Tab order until its script runs" do
    render_toolbar

    expect(page).to have_css("button", count: 2)
    expect(page).to have_no_css("[tabindex]")
  end

  it "runs your controller and action beside its own" do
    render_toolbar(data: { controller: "shop", action: "shop#save" })

    toolbar = page.find("[role='toolbar']")
    expect(toolbar["data-controller"].split).to eq(%w[toolbar shop])
    expect(toolbar["data-action"].split).to include("keydown->toolbar#move", "shop#save")
  end

  it "refuses a blank label and an unknown orientation" do
    expect { render_toolbar(label: " ") }.to raise_error(ArgumentError, /label: can't be blank/)
    expect { render_toolbar(orientation: :diagonal) }.to raise_error(ArgumentError, /:horizontal, :vertical/)
  end
end
