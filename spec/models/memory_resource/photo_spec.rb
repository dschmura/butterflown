require "rails_helper"

RSpec.describe MemoryResource, "as a photo", :photos, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:viewer) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  describe "what it carries" do
    it "needs alt text describing what is in it, apart from any caption" do
      expect { photo_on(memory, by: author, alt_text: " ") }.to raise_error(ActiveRecord::RecordInvalid)
      expect(photo_on(memory, by: author, body: "Closing night, 1998")).to have_attributes(alt_text: "The cast on stage, bowing", body: "Closing night, 1998")
    end

    it "keeps its alt text, date taken and place encrypted at rest" do
      photo = photo_on(memory, by: author, taken_on: "1998-05-02", place: "Jones Hall")

      raw = MemoryResource.connection.select_one(MemoryResource.sanitize_sql([ "SELECT alt_text, taken_on, place FROM memory_resources WHERE id = ?", photo.id ]))
      expect(raw.values.join).not_to include("bowing", "1998", "Jones")
      expect(photo.reload).to have_attributes(taken_on: "1998-05-02", place: "Jones Hall")
    end

    it "takes alt text and those details only on a photo" do
      expect(build(:memory_resource, memory: memory, contributor: author, alt_text: "x")).not_to be_valid
      expect(build(:memory_resource, memory: memory, contributor: author, place: "Jones Hall")).not_to be_valid
    end
  end

  describe "the date taken and the place" do
    let(:photo) { photo_on(memory, by: author, taken_on: "1998-05-02", place: "Jones Hall") }

    it "are shown only to whoever added the photo, unless they choose to share them" do
      expect([ photo.details_shown_to?(author), photo.details_shown_to?(viewer) ]).to eq([ true, false ])

      photo.update!(share_details: true)

      expect(photo.details_shown_to?(viewer)).to be(true)
    end
  end

  describe "the stored file" do
    it "is cleaned after upload: the embedded location goes, and only then is it served" do
      photo = photo_on(memory, by: author)
      expect(photo).not_to be_ready_to_serve

      photo.clean_photo!

      expect(photo.reload).to be_ready_to_serve
      expect(embedded_location?(photo.photo.download)).to be(false)
    end

    it "is cleaned by a job queued on upload" do
      expect { photo_on(memory, by: author) }.to have_enqueued_job(PhotoCleaningJob)
    end

    it "is cleaned once" do
      photo = photo_on(memory, by: author).tap(&:clean_photo!)
      cleaned_blob = photo.reload.photo.blob

      photo.clean_photo!

      expect(photo.reload.photo.blob).to eq(cleaned_blob)
    end
  end
end
