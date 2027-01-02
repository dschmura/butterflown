require "rails_helper"

# The last date given, offered to a photo or file on the form that has none. See /docs/developer/screens.
RSpec.describe "Offering a date already given on a memory's form", :photos, type: :system, community_members: true, taking_part: true, word_files: true do
  def editing(*photos, files: [], date: nil)
    community = lakeside
    author = member_in(community)
    memory = community.post_memory(author: author, happened: date, resources: [ { kind: "written_reflection", body: "Flat calm." },
      *photos.map { |taken_on| { kind: "photo", photo: Rack::Test::UploadedFile.new(jpeg_tempfile, "image/jpeg"), alt_text: "The dock", taken_on: taken_on } },
      *files.map { |caption| file_part(uploaded_into(community, by: author), caption: caption) } ]).tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    memory
  end

  def open_photo(number) = click_button(step_text("change", number: number, description: "The dock"))

  def offer(date) = step_text("use_date", date: date)

  def date_the_open_one(year, part = nil)
    within("[data-current] [data-moment]") do
      fill_in form_text("when.year"), with: year
      select part, from: form_text("when.part") if part
    end
  end

  it "fills in the last date given in one press, on a photo and on a file, and saves it" do
    memory = editing(nil, nil, files: [ "The programme" ])
    open_photo(1)
    expect(page).to have_no_css("[data-date-offer]")
    date_the_open_one "1987", I18n.t("memories.moment.seasons.winter")
    within("[data-current]") { check form_text("when.around") }
    click_button step_text("next")
    expect_aaa_in_both_themes
    click_button offer("Around winter 1987")

    expect(page).to have_css("[data-current] [data-year]:focus")
    expect(page).to have_css("[role=status]", text: step_text("date_used", date: "Around winter 1987"), visible: :all)
    expect(page).to have_no_css("[data-date-offer]")
    click_button step_text("next")
    click_button offer("Around winter 1987")
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("#memory-heading")
    expect(memory.reload.own_parts.reject(&:kind_written_reflection?).map(&:taken_on)).to eq([ "1987-24~" ] * 3)
  end

  it "never offers the memory's own date, nor fills in the place with a date" do
    editing(nil, nil, date: "1979")
    open_photo(1)
    expect(page).to have_css("[data-current] [data-year]")
    expect(page).to have_no_css("[data-date-offer]")
    date_the_open_one "1987"
    within("[data-current]") { fill_in form_text("place_label"), with: "The boathouse" }
    click_button step_text("next")

    click_button offer("1987")

    expect(page).to have_css("[data-current] [data-year]:focus")
    expect(find("[data-current]")).to have_field(form_text("place_label"), with: "")
  end

  it "offers the nearest before it until one is given, and never over a date already there" do
    editing("1985", "1986-05-02", nil, "1990")
    open_photo(3)
    expect(page).to have_button(offer("May 02, 1986"))
    date_the_open_one "198"
    expect(page).to have_no_css("[data-date-offer]")
    click_button step_text("previous")
    expect(page).to have_no_css("[data-date-offer]")
    click_button step_text("next")
    click_button form_text("when.clear")

    expect(page).to have_button(offer("May 02, 1986"))
  end

  it "offers the last given before the nearest, and not one cleared or taken off since" do
    editing("1985", nil, nil)
    open_photo(3)
    date_the_open_one "1999"
    click_button step_text("previous")
    expect(page).to have_button(offer("1999"))

    click_button step_text("next")
    click_button form_text("when.clear")
    click_button step_text("previous")
    expect(page).to have_button(offer("1985"))
    click_button step_text("done")
    from_the_menu_of(1, "remove_one")
    open_photo(1)

    expect(page).to have_no_css("[data-date-offer]")
  end

  it "still offers the last given once it was used and cleared on another" do
    editing("1985", nil, nil)
    open_photo(3)
    date_the_open_one "1999"
    click_button step_text("previous")
    click_button offer("1999")

    click_button form_text("when.clear")

    expect(page).to have_button(offer("1999"))
  end
end
