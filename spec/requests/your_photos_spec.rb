require "rails_helper"

# Your photos: every photo the signed-in person has added, in any community, and where each is. /docs/developer/memories
RSpec.describe "Your photos", :photos, type: :request, community_members: true, taking_part: true do
  include PhotoHelpers

  def photo_in(community, by:, visibility: "community", title: nil, **)
    photo_on(community_memory(community, by, visibility: visibility, title: title), by: by, **).owned_photo
  end

  def card(photo) = parsed_page.at_css("[data-photo='#{photo.id}']")

  it "asks someone signed out to sign in, for the page and for a photo" do
    community = lakeside
    photo = photo_in(community, by: member_in(community))

    answers = [ photos_path, photo_path(photo) ].map { |path| get(path).then { response.location } }

    expect(answers).to eq([ new_session_url, new_session_url ])
  end

  it "shows the person's photos from every community, newest first, each with the memory it is in and nobody else's" do
    me = create(:user)
    school = lakeside
    club = create(:workspace, name: "Harbor Rowing", max_members: 20)
    [ school, club ].each { |community| member_in(community, user: me) }
    regatta = photo_in(school, by: me, title: "The regatta", alt_text: "Boats at the start", taken_on: "May 1998", place: "The pond")
    draft = photo_in(club, by: me, visibility: "only_me", alt_text: nil)
    theirs = photo_in(school, by: member_in(school), alt_text: "Somebody else's")
    sign_in(me)

    get photos_path

    expect(parsed_page.css("[data-photo]").map { |found| found["data-photo"].to_i }).to eq([ draft.id, regatta.id ])
    expect(card(theirs)).to be_nil
    expect(card(regatta).text.squish).to include("Boats at the start", "May 1998 · The pond", "The regatta", "Lakeside School")
    expect(card(regatta).at_css("a[href='#{workspace_memory_path(school, regatta.parts.sole.memory)}']")).to be_present
    expect(card(regatta).at_css("img").to_h).to include("alt" => "Boats at the start", "src" => photo_path(regatta, size: "small"))
    expect(card(draft).text.squish).to include(I18n.t("photos.index.undescribed", file: "stage.jpg", date: I18n.l(Date.current, format: :long)), "Harbor Rowing")
    expect(card(draft).at_css("[role='alertdialog']").text).to include(I18n.t("photos.delete.unnamed", file: "stage.jpg", date: I18n.l(Date.current, format: :long)))
  end

  it "says a photo is in a memory they can't open now, naming neither the memory nor the reason" do
    community = lakeside
    author = member_in(community)
    me = member_in(community)
    memory = community_memory(community, author, title: "The regatta")
    photo = photo_on(memory, by: me).owned_photo
    memory.update!(visibility: "only_me")
    sign_in(me)

    get photos_path

    expect(card(photo).text).to include(I18n.t("photos.index.out_of_sight"))
    expect(card(photo).text).not_to include("The regatta", "Lakeside School")
    expect(card(photo).css("a")).to be_empty
  end

  it "keeps a photo taken off its memory, or whose memory is gone, in no memory" do
    community = lakeside
    me = member_in(community)
    taken_off = photo_on(community_memory(community, me), by: me).tap(&:destroy!).owned_photo
    memory_gone = photo_in(community, by: me).tap { |photo| photo.parts.sole.memory.destroy! }
    sign_in(me)

    get photos_path

    expect([ taken_off, memory_gone ].map { |photo| card(photo).text.squish }).to all(include(I18n.t("photos.index.unused")))
    expect(card(taken_off).text).not_to include(I18n.t("photos.index.out_of_sight"))
    expect(get(photo_path(taken_off)).then { response.status }).to eq(200)
  end

  it "opens nothing in a community they came back to until they finish its joining steps" do
    community = lakeside
    me = member_in(community)
    photo = photo_on(community_memory(community, member_in(community), title: "The regatta"), by: me).owned_photo
    community.memberships.find_by!(user: me).update!(joining_step: "guidelines")
    sign_in(me)

    get photos_path

    expect(card(photo).text).to include(I18n.t("photos.index.out_of_sight"))
    expect(card(photo).text).not_to include("The regatta")
  end

  def picture(name, bytes = jpeg_with_location) = Rack::Test::UploadedFile.new(StringIO.new(bytes), "image/jpeg", original_filename: name)

  it "adds photos to the person's own, in no memory" do
    me = create(:user)
    sign_in(me)

    post photos_path, params: { photos: [ picture("boat.jpg"), picture("dock.jpg") ] }

    expect(response).to redirect_to(photos_path)
    expect(flash[:notice]).to eq(I18n.t("photos.create.added", count: 2))
    expect(get(photos_path).then { parsed_page.css("[data-photo]").size }).to eq(2)
    expect(me.photos.in_no_memory.count).to eq(2)
  end

  it "names a photo it refuses, and why, beside those it added" do
    me = create(:user)
    sign_in(me)

    post photos_path, params: { photos: [ picture("boat.jpg"), picture("notes.jpg", "not a picture") ] }

    expect(response).to have_http_status(:unprocessable_content)
    said = parsed_page.at_css("[data-photos-refused]").text.squish
    expect(said).to include(I18n.t("photos.create.added", count: 1), I18n.t("photos.add.not_added"), "“notes.jpg”: The photo")
    expect(me.photos.count).to eq(1)
  end

  it "takes uploads only: nothing chosen, or the id of a stored file, adds nothing" do
    me = create(:user)
    stored = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(jpeg_with_location), filename: "theirs.jpg", content_type: "image/jpeg")
    sign_in(me)

    [ {}, { photos: "" }, { photos: [ stored.signed_id ] } ].each do |sent|
      post photos_path, params: sent
      expect(flash[:alert]).to eq(I18n.t("photos.create.none_chosen"))
    end

    expect(Photo.count).to eq(0)
  end

  it "answers the page's script for one photo: added, refused with the reason, or out of room" do
    me = create(:user)
    sign_in(me)
    send_one = lambda do |photo|
      post photos_path, params: { photos: [ photo ] }, headers: { "Accept" => "application/json" }
      [ response.status, (response.parsed_body["full"] if response.body.present?) ]
    end

    expect(send_one.call(picture("boat.jpg"))).to eq([ 201, nil ])
    expect(send_one.call(picture("notes.jpg", "not a picture"))).to eq([ 422, false ])
    expect(response.parsed_body["refusal"]).to start_with("The photo")
    allow(Photo::Allowance).to receive(:bytes).and_return(1)
    expect(send_one.call(picture("dock.jpg"))).to eq([ 422, true ])
  end

  it "keeps adding to a sensible number an hour" do
    sign_in(create(:user))
    with_real_rate_limits
    PhotosController::UPLOADS_AN_HOUR.times { post photos_path }

    post photos_path, params: { photos: [ picture("boat.jpg") ] }

    expect(response).to redirect_to(photos_path)
    expect(flash[:alert]).to eq(I18n.t("photos.create.rate_limited"))
    post photos_path, params: { photos: [ picture("boat.jpg") ] }, headers: { "Accept" => "application/json" }
    expect([ response.status, response.parsed_body["error"] ]).to eq([ 429, I18n.t("photos.create.rate_limited") ])
    expect(Photo.count).to eq(0)
  end

  it "asks someone signed out to sign in before adding" do
    post photos_path, params: { photos: [ picture("boat.jpg") ] }

    expect(response).to redirect_to(new_session_url)
    expect(Photo.count).to eq(0)
  end

  it "says how much of the allowance photos in no memory take up" do
    community = lakeside
    me = member_in(community)
    part = photo_on(community_memory(community, me), by: me)
    sign_in(me)
    line = -> { get(photos_path).then { parsed_page.at_css("[data-photo-allowance]").text } }

    expect(line.call).to eq(I18n.t("photos.index.allowance", total: "500 MB"))

    part.destroy!
    expect(line.call).to match(/\APhotos that aren’t in a memory take up \d+(\.\d+)? (Bytes|KB) of your 500 MB\.\z/)
  end

  it "says so when there are none yet" do
    sign_in(create(:user))

    get photos_path

    expect(response.body).to include(I18n.t("photos.index.none"))
  end

  it "asks the database the same number of questions for two photos as for eight" do
    community = lakeside
    me = member_in(community)
    2.times { photo_in(community, by: me, title: "A day") }
    sign_in(me)
    get photos_path
    few = selects_for(photos_path)
    6.times { photo_in(community, by: me, title: "A day") }

    expect(selects_for(photos_path)).to eq(few)
  end

  it "gives a photo to its owner alone, as a JPEG cached by nobody" do
    community = lakeside
    me = member_in(community)
    photo = photo_in(community, by: me)
    asked_by = lambda do |user|
      sign_in(user)
      get photo_path(photo)
      response.status
    end

    expect(asked_by.call(member_in(community))).to eq(404)
    expect(asked_by.call(me)).to eq(200)
    expect(response.media_type).to eq("image/jpeg")
    expect(response.headers.to_h).to include("cache-control" => "private, no-store", "x-content-type-options" => "nosniff")
    expect(response.body).to eq(photo.image.download)
  end

  it "deletes a photo for good, after naming the memories it comes off" do
    community = lakeside
    me = member_in(community)
    photo = photo_in(community, by: me, title: "The regatta", alt_text: "Boats at the start")
    sign_in(me)
    get photos_path
    dialog = card(photo).at_css("[role='alertdialog']")
    expect(dialog.text.squish).to include("Boats at the start", "“The regatta” in Lakeside School")

    delete dialog.at_css("form")["action"]

    expect(response).to redirect_to(photos_path)
    expect(flash[:notice]).to eq(I18n.t("photos.destroy.deleted"))
    expect(Photo.exists?(photo.id)).to be(false)
    expect(get(photo_path(photo)).then { response.status }).to eq(404)
  end

  it "names no memory they can't open now before deleting, and says there is one" do
    community = lakeside
    me = member_in(community)
    memory = community_memory(community, member_in(community), title: "The regatta")
    photo = photo_on(memory, by: me).owned_photo
    memory.update!(visibility: "only_me")
    sign_in(me)

    get photos_path

    dialog = card(photo).at_css("[role='alertdialog']").text.squish
    expect(dialog).to include(I18n.t("photos.delete.out_of_sight"))
    expect(dialog).not_to include("The regatta", "Lakeside School")
  end

  it "keeps a photo that can't be deleted now, and says so without saying why" do
    community = lakeside
    me = member_in(community)
    photo = photo_in(community, by: me)
    flag_on(photo.parts.sole, by: member_in(community)).hide_now!(by: member_in(community, :admin))
    sign_in(me)

    delete photo_path(photo)

    expect(response).to redirect_to(photos_path)
    expect(flash[:alert]).to eq(I18n.t("activerecord.errors.models.photo.attributes.base.in_a_memory_that_cannot_change"))
    expect(Photo.exists?(photo.id)).to be(true)
  end

  it "answers a delete of someone else's photo as one that doesn't exist" do
    community = lakeside
    theirs = photo_in(community, by: member_in(community))
    sign_in(member_in(community))
    get photos_path
    answers = [ theirs.id, 0 ].map { |id| delete(photo_path(id)).then { [ response.status, response.location, flash.to_h ] } }

    expect(answers.uniq.size).to eq(1)
    expect(Photo.exists?(theirs.id)).to be(true)
  end

  it "is linked from their home" do
    sign_in(create(:user))

    get home_path

    expect(parsed_page.at_css("a[href='#{photos_path}']").text).to eq(I18n.t("homes.show.your_photos"))
  end
end
