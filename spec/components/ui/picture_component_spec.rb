# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::PictureComponent, type: :component do
  it "loads the picture when asked to at once" do
    render_inline(described_class.new(src: "/icon.png", alt: "Logo", loading: :eager))

    expect(page).to have_css("img[loading=eager]")
  end

  it "falls back to lazy when the browser would not know the loading value" do
    render_inline(described_class.new(src: "/icon.png", alt: "Logo", loading: :later))

    expect(page).to have_css("img[loading=lazy]")
  end
end
