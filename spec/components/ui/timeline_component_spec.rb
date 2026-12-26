require "rails_helper"

RSpec.describe UI::TimelineComponent, type: :component do
  it "marks a failure with a red dot" do
    render_inline(described_class.new) { |timeline| timeline.with_item(title: "Deploy failed", variant: :danger) }

    expect(page).to have_css("li", text: "Deploy failed")
    expect(page).to have_css("li [aria-hidden=true].bg-danger", visible: :all)
  end

  it "raises on the old name for danger, in production too, where the dot would change colour" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    expect { render_inline(described_class.new) { |timeline| timeline.with_item(title: "Deploy failed", variant: :destructive) } }
      .to raise_error(ArgumentError, /use variant: :danger instead of variant: :destructive/)
  end
end
