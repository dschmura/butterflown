require "rails_helper"

# The page that arranges a set, proven on TestHolder (spec/support/test_holders.rb): photos, three at most, labelled front or back.
RSpec.describe "A page with a set of files", type: :system do
  include StoredFileFixtures

  def visit_set_of(count)
    workspace = create(:workspace)
    owner = sign_in_new_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    files = Array.new(count) { |index| ready_photo(holder, owner, "Photo #{%w[A B C][index]}") }
    visit "/test_holders/#{workspace.slug}/test_holders/#{holder.id}/set"
    [ holder, files ]
  end

  def ready_photo(holder, uploader, description)
    holder.add_to_photos!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:).tap do |photo|
      photo.process(photo.revision)
      photo.update!(description:)
    end
  end

  def names_in_order = all("ol > li p.font-medium").map(&:text)

  def focused = page.evaluate_script("document.activeElement.textContent.trim().replace(/\\s+/g, ' ')")

  it "moves a file by keyboard alone, says where it went, and keeps the focus on it" do
    visit_set_of(3)
    expect(names_in_order).to eq([ "Photo A", "Photo B", "Photo C" ])
    expect(page).to have_no_button("Move up Photo A")
    expect(page).to have_no_button("Move down Photo C")
    expect_aaa_in_both_themes

    find_button("Move up Photo C").send_keys(:enter)

    expect(page).to have_text("Moved to place 2 of 3.")
    expect(names_in_order).to eq([ "Photo A", "Photo C", "Photo B" ])
    expect(focused).to eq("Move up Photo C")
  end

  it "keeps the focus in the set when the button that moved a file is gone" do
    visit_set_of(2)

    find_button("Move up Photo B").send_keys(:enter)

    expect(page).to have_text("Moved to place 1 of 2.")
    expect(focused).to include("Photo B")
  end

  it "labels a file, and adds one until the set is full" do
    holder, files = visit_set_of(2)

    select "Back", from: "Label Photo B"
    click_button "Save label Photo B"
    expect(page).to have_text("Label saved.")
    expect(files.last.reload.label).to eq("back")

    attach_file "Add to Photos", Rails.root.join("spec/fixtures/files/stored_files/gps.jpg")
    select "Front", from: "Label", exact: true
    click_button "Upload Add to Photos"

    expect(page).to have_text("Being prepared")
    expect(page).to have_text("This holds up to 3 files. Remove one to add another.")
    expect(page).to have_no_field("Add to Photos")
    expect(holder.photos_files.last.label).to eq("front")
    expect_aaa_in_both_themes
  end

  it "says when a set is empty" do
    visit_set_of(0)

    expect(page).to have_text("Nothing here yet.")
    expect_aaa_in_both_themes
  end
end
