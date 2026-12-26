# frozen_string_literal: true

require "rails_helper"

# Parity: UI::ButtonComponent reproduces the app's .btn-* button system
# (app/assets/tailwind/application.css @layer components) so new code can use the
# gem component and look identical to existing .btn-primary/.btn-secondary/etc.
RSpec.describe UI::ButtonComponent, "app .btn-* parity", type: :component do
  it "applies the app's button classes for each variant and tone" do
    { %i[solid primary] => "btn-primary",
      %i[outline neutral] => "btn-secondary",
      %i[solid danger] => "btn-danger",
      %i[text primary] => "btn-touch-target btn-text btn-text-interactive",
      %i[text danger] => "btn-touch-target btn-text btn-text-danger" }.each do |(variant, tone), classes|
      render_inline(described_class.new("Save", variant:, tone:))

      expect(page.find("button", text: "Save")[:class]).to eq(classes)
    end
  end

  it "renders an inert button unless a type is given" do
    render_inline(described_class.new("Open"))
    expect(page.find("button")[:type]).to eq("button")
  end

  it "raises on an old name, saying what to write" do
    { primary: "variant: :solid, tone: :primary", secondary: "variant: :outline, tone: :neutral",
      destructive: "variant: :solid, tone: :danger", text_danger: "variant: :text, tone: :danger" }.each do |old, now|
      expect { described_class.new("Save", variant: old) }
        .to raise_error(ArgumentError, "button: use #{now} instead of variant: #{old.inspect}")
    end
  end

  it "raises on an old name in production too, where a Delete button would look like any other" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    expect { described_class.new("Delete", variant: :danger) }.to raise_error(ArgumentError)
  end

  it "raises ArgumentError on an unproven (variant, tone) cell (fail-loud in dev/test)" do
    expect {
      described_class.new("Save", variant: :solid, tone: :neutral)
    }.to raise_error(ArgumentError, /unproven cell \[:solid, :neutral\]/)
  end

  # ---- Size axis (A8) -------------------------------------------------------------

  it "size: :icon adds the 44×44 square overrides" do
    render_inline(described_class.new("×", variant: :solid, tone: :primary, size: :icon))
    classes = page.find("button")[:class]
    expect(classes).to include("min-w-[var(--form-input-height)]")
    expect(classes).to include("px-0")
  end

  # ---- Rendering / fallback -------------------------------------------------------

  it "renders as a link when href is given" do
    render_inline(described_class.new("Home", href: "/"))
    expect(page).to have_link("Home", href: "/")
  end

  it "falls back to [:solid, :primary] in production instead of raising" do
    # Replace Rails.env with a fresh production inquirer for this example rather than
    # stubbing a method on the shared, memoized Rails.env object.
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
    render_inline(described_class.new("Save", variant: :solid, tone: :neutral))
    expect(page.find("button")[:class]).to include("btn-primary") # primary styling
  end
end
