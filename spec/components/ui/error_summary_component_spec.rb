# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::ErrorSummaryComponent, type: :component do
  def render_errors(*items)
    render_inline(described_class.new(items: items))
  end

  it "keeps Turbo away from a link to a field, so following it keeps what people typed" do
    render_errors({ message: "Name can't be blank", href: "#project_name" })

    expect(page).to have_css("a[href='#project_name'][data-turbo='false']", exact_text: "Name can't be blank")
  end

  it "leaves a link to another page to Turbo" do
    render_errors({ message: "Your plan is full", href: "/plans" })

    expect(page).to have_css("a[href='/plans']:not([data-turbo])", exact_text: "Your plan is full")
  end
end
