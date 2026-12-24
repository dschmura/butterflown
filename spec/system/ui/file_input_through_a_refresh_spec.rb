require "rails_helper"

RSpec.describe "A file input that names the chosen files while the page refreshes itself", type: :system do
  it "keeps the names, and the files" do
    visit "/rails/view_components/ui/file_input_component/show_selection"
    attach_file "demo_gallery[]", Rails.root.join("spec/fixtures/files/avatar.png").to_s
    expect(page).to have_css("li", exact_text: "avatar.png")

    refresh_this_page

    expect(page).to have_css("li", exact_text: "avatar.png")
    expect(find("[data-file-input-target=status]", visible: :all).text(:all)).to eq("1 file selected: avatar.png")
    expect(cdp_evaluate("document.querySelector('input[type=file]').files.length")).to eq(1)
  end
end
