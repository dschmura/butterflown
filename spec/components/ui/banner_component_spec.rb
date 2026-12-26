require "rails_helper"

RSpec.describe UI::BannerComponent, type: :component do
  it "shows a failure on the danger surface" do
    render_inline(described_class.new("Payments are failing.", variant: :danger))

    expect(page).to have_css("[role=region].bg-danger-surface.text-danger", text: "Payments are failing.")
  end

  it "raises on the old name for danger, in production too, where a failure would look like ordinary news" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    expect { described_class.new("Payments are failing.", variant: :destructive) }
      .to raise_error(ArgumentError, "banner: use variant: :danger instead of variant: :destructive")
  end
end
