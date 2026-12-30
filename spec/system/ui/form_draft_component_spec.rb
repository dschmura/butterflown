# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Form draft notice", type: :system do
  # The two buttons stand just before the first field.
  def come_back_to_a_draft
    sign_in_via_cookie(create(:user))
    visit "/draft_harness"
    fill_in "Title", with: "Half a title"
    wait_for_draft("harness-main")
    visit "/draft_harness"
    expect(page).to have_text(I18n.t("form_draft.notice"))
    find_field("Title").click
    cdp_press("Shift+Tab")
    expect(page).to have_css("button:focus", exact_text: I18n.t("form_draft.discard"))
  end

  it "passes AAA in both themes" do
    visit "/rails/view_components/ui/form_draft_component/default"

    expect(page).to have_button(I18n.t("form_draft.recover"))
    expect_aaa_in_both_themes(include: [ "[data-form-draft-target='notice']" ])
  end

  it "makes bringing the words back the main button, and throwing them away the quiet one" do
    visit "/rails/view_components/ui/form_draft_component/default"

    expect(page).to have_css(".btn-secondary", count: 1, text: I18n.t("form_draft.recover"))
    expect(page).to have_css(".btn-text", count: 1, text: I18n.t("form_draft.discard"))
  end

  it "brings the draft back with a keyboard" do
    come_back_to_a_draft

    cdp_press("Shift+Tab")
    cdp_press("Enter")

    expect(page).to have_field("Title", with: "Half a title")
    expect(page).to have_no_text(I18n.t("form_draft.notice"))
  end

  it "throws the draft away with a keyboard" do
    come_back_to_a_draft

    cdp_press("Enter")

    expect(page).to have_no_text(I18n.t("form_draft.notice"))
    expect(page).to have_field("Title", with: "")
  end
end
