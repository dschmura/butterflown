# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::GalleryComponent, type: :component do
  it "offers a larger file to the lightbox and keeps the small one in the grid" do
    render_inline(described_class.new) do |gallery|
      gallery.with_image(src: "/small.jpg", full_src: "/large.jpg", alt: "Forest")
    end

    expect(page).to have_css("button[data-gallery-src-param='/large.jpg'] img[src='/small.jpg']")
  end

  it "has no previous or next button for a single picture" do
    render_inline(described_class.new) { |gallery| gallery.with_image(src: "/small.jpg", alt: "Forest") }

    expect(page).to have_button("Close", visible: :all)
    expect(page).to have_no_button("Next image", visible: :all)
    expect(page).to have_no_button("Previous image", visible: :all)
  end

  it "names the lightbox for screen readers" do
    render_inline(described_class.new) { |gallery| gallery.with_image(src: "/small.jpg", alt: "Forest") }

    expect(page).to have_css("dialog[aria-label='Enlarged image']", visible: :all)
  end
end
