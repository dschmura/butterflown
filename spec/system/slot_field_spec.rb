require "rails_helper"

RSpec.describe "A page with two file slot forms", type: :system do
  it "names each form's input and button apart and passes the AAA audit in both themes" do
    workspace = create(:workspace)
    sign_in_new_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    visit "/test_holders/#{workspace.slug}/test_holders/#{holder.id}"

    ids = all("input[type='file']").map { it[:id] }
    expect(ids.size).to eq(2)
    expect(ids.uniq.size).to eq(2)
    expect(page).to have_field("Upload a picture", type: "file")
    expect(page).to have_field("Upload a recording", type: "file")
    expect(page).to have_button("#{I18n.t('stored_files.slot_field.submit')} Upload a picture")
    expect(page).to have_button("#{I18n.t('stored_files.slot_field.submit')} Upload a recording")
    axe_options = { runOnly: { type: "tag", values: [ "wcag2aaa" ] } }
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations: #{axe_violations_in_both_themes(axe_options).join("\n")}"
  end
end
