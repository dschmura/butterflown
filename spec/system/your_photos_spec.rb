require "rails_helper"

RSpec.describe "Your photos", :photos, type: :system, community_members: true, taking_part: true do
  include PhotoHelpers

  def signed_in_with_photos(count)
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, me, title: "The regatta")
    count.times { |number| photo_on(memory, by: me, alt_text: "Boat #{number + 1}") }
    sign_in_via_form(me)
  end

  it "goes from home to the photos, and from a photo to its memory" do
    signed_in_with_photos(2)
    visit home_path
    click_link I18n.t("homes.show.your_photos")

    expect(page).to have_css("h1", text: I18n.t("photos.index.heading"))
    expect(page).to have_css("img[alt='Boat 1']")
    within("[data-photo]", match: :first) { click_link "The regatta" }

    expect(page).to have_css("h1", text: "The regatta")
  end

  it "fits a phone" do
    signed_in_with_photos(3)

    with_viewport(390, 844) do
      visit photos_path
      expect(page).to have_css("[data-photo]", count: 3)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
    end
  end

  it "deletes a photo once asked, by keyboard, and keeps it when the answer is no" do
    signed_in_with_photos(2)
    visit photos_path
    opener = find_button("#{I18n.t("photos.delete.button")} Boat 1")

    opener.send_keys(:enter)
    within("[role='alertdialog']") { click_button I18n.t("modals.cancel") }
    expect(page).to have_no_css("[role='alertdialog']")
    expect(page).to have_css("[data-photo]", count: 2)

    opener.send_keys(:enter)
    within("[role='alertdialog']") { click_button I18n.t("photos.delete.confirm") }

    expect(page).to have_text(I18n.t("photos.destroy.deleted"))
    expect(page).to have_css("[data-photo]", count: 1)
    expect(page).to have_no_css("img[alt='Boat 1']")
  end

  def files(names_to_bytes)
    folder = Dir.mktmpdir
    names_to_bytes.map { |name, bytes| File.join(folder, name).tap { |path| File.binwrite(path, bytes) } }
  end

  def add_photos_from(*paths)
    attach_file I18n.t("photos.add.label"), paths
    click_button I18n.t("photos.add.button")
  end

  it "adds more photos at once than the form alone takes, and shows them" do
    signed_in_with_photos(1)
    visit photos_path

    add_photos_from(*files(Array.new(12) { |number| [ "boat-#{number}.jpg", jpeg_with_location ] }))

    expect(page).to have_css("[role=status]", text: I18n.t("photos.create.added", count: 12), wait: 20)
    expect(page).to have_css("[data-photo]", count: 13)
    expect(page).to have_no_css("[data-photos-refused]")
    expect_aaa_in_both_themes
    click_button "#{I18n.t("photos.delete.button")} Boat 1"
    within("[role='alertdialog']") { click_button I18n.t("photos.delete.confirm") }
    expect(page).to have_text(I18n.t("photos.destroy.deleted"))
  end

  it "adds the good ones and puts the keyboard on what was refused" do
    signed_in_with_photos(1)
    visit photos_path

    add_photos_from(*files("notes.jpg" => "not a picture", "boat.jpg" => jpeg_with_location))

    expect(page).to have_css("[data-photos-refused]:focus", text: "notes.jpg")
    expect(page).to have_css("[data-photos-refused]", text: I18n.t("photos.create.added", count: 1))
    expect(page).to have_css("[data-photo]", count: 2)
    expect_aaa_in_both_themes
  end

  it "stops when there is no room left, and says how many weren't sent" do
    signed_in_with_photos(1)
    visit photos_path
    allow(Photo::Allowance).to receive(:bytes).and_return(1)

    add_photos_from(*files(Array.new(3) { |number| [ "boat-#{number}.jpg", jpeg_with_location ] }))

    expect(page).to have_css("[data-photos-refused]", text: "boat-0.jpg")
    expect(page).to have_css("[data-photos-refused]", text: I18n.t("photos.add.script.left_other", count: 2))
    expect(page).to have_css("[data-photo]", count: 1)
  end
end
