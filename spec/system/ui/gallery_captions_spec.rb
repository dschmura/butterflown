require "rails_helper"

RSpec.describe "Captions in a gallery", type: :system do
  def caption_opacity = cdp_evaluate("getComputedStyle(document.querySelector('figcaption')).opacity")

  def without_a_lightbox
    allow(UI::GalleryComponent).to receive(:new).and_wrap_original { |build, **options| build.call(**options, lightbox: false) }
  end

  it "shows when the keyboard reaches the picture, whose name includes it" do
    cdp_emulate_reduced_motion
    visit "/rails/view_components/ui/gallery_component/default"
    expect(caption_opacity).to eq("0")

    tab_until_focused "button:has(figcaption)"

    expect(caption_opacity).to eq("1")
    expect(page).to have_button("Enlarge City street, Downtown", exact: true)
  end

  it "always shows without a lightbox, in colours that pass AAA" do
    without_a_lightbox
    visit "/rails/view_components/ui/gallery_component/default"

    expect(caption_opacity).to eq("1")
    expect_aaa_in_both_themes(include: [ "[data-test=gallery]" ])
  end
end
