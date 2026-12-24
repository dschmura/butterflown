require "rails_helper"

RSpec.describe "An embedded X post before X's script has drawn it", type: :system do
  def embed_a_post
    allow(UI::EmbedComponent).to receive(:new).and_wrap_original { |build, **| build.call(url: "https://x.com/someone/status/20") }
    cdp_intercept("platform.twitter.com") { |request| request.abort }
  end

  it "is a link that says what it is, with its whole focus outline" do
    embed_a_post
    visit "/rails/view_components/ui/embed_component/youtube"

    expect(page).to have_link("Post on X", href: "https://twitter.com/i/status/20")
    tab_until_focused "[data-test=embed] a"
    expect(outline_is_cut_off?).to be(false)
    expect_aaa_in_both_themes(include: [ "[data-test=embed]" ])
  end
end
