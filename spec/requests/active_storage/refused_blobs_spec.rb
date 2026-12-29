require "rails_helper"

RSpec.describe "Active Storage's stock routes", type: :request do
  include StoredFileFixtures

  def signed_in_with_file
    uploader = create(:user)
    sign_in(uploader)
    ready_stored_file(uploader:)
  end

  def other_blob
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
  end

  describe "for a stored file's blob" do
    it "refuses the blob redirect" do
      stored_file = signed_in_with_file

      get rails_storage_redirect_path(stored_file.file.blob)

      expect(response).to have_http_status(:not_found)
    end

    it "refuses the blob proxy" do
      stored_file = signed_in_with_file

      get rails_storage_proxy_path(stored_file.file.blob)

      expect(response).to have_http_status(:not_found)
    end

    it "refuses the original's blob" do
      stored_file = signed_in_with_file

      get rails_storage_proxy_path(stored_file.original.blob)

      expect(response).to have_http_status(:not_found)
    end

    it "refuses a sized copy's own blob" do
      stored_file = signed_in_with_file

      get rails_storage_proxy_path(stored_file.sized(640).image.blob)

      expect(response).to have_http_status(:not_found)
    end

    it "refuses the representation redirect" do
      stored_file = signed_in_with_file

      get rails_storage_redirect_path(stored_file.sized(640))

      expect(response).to have_http_status(:not_found)
    end

    it "refuses the representation proxy, and makes no new variant first" do
      stored_file = signed_in_with_file
      variant = stored_file.file.variant(resize_to_limit: [ 10, 10 ])

      expect { get rails_storage_proxy_path(variant) }.not_to change(ActiveStorage::VariantRecord, :count)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "for an image a rich text still embeds as a bare blob" do
    def embedded(bytes, filename:, content_type:)
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename:, content_type:)
      create(:document).update!(body: %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
      blob
    end

    def embedded_photo = embedded(fixture_bytes("gps.jpg"), filename: "family-at-home.jpg", content_type: "image/jpeg")

    def stripping(blob) = blob.variant(resize_to_limit: [ 1024, 768 ], saver: { strip: true })

    def gps_tags(bytes)
      Tempfile.create([ "served", ".jpg" ], binmode: true) do |file|
        file.write(bytes)
        file.flush
        JSON.parse(`exiftool -j -n #{Shellwords.escape(file.path)}`).first.keys.grep(/GPS/)
      end
    end

    it "refuses the raw blob redirect" do
      blob = embedded_photo

      get rails_storage_redirect_path(blob)

      expect(response).to have_http_status(:not_found)
    end

    it "refuses the raw blob proxy" do
      blob = embedded_photo

      get rails_storage_proxy_path(blob)

      expect(response).to have_http_status(:not_found)
    end

    it "refuses a representation that keeps the metadata" do
      blob = embedded_photo

      get rails_storage_proxy_path(blob.variant(resize_to_limit: [ 1024, 768 ]))

      expect(response).to have_http_status(:not_found)
    end

    it "refuses the raw blob of a variant made before it was refused" do
      blob = embedded_photo
      variant = blob.variant(resize_to_limit: [ 100, 100 ]).processed

      get rails_storage_proxy_path(variant.image.blob)

      expect(response).to have_http_status(:not_found)
    end

    it "serves a stripping representation with no GPS and a neutral name: the 2026-12-08 check, inverted" do
      blob = embedded_photo
      expect(gps_tags(fixture_bytes("gps.jpg"))).not_to be_empty

      get rails_storage_redirect_path(stripping(blob))
      follow_redirect!

      expect(response).to have_http_status(:ok)
      expect(gps_tags(response.body)).to be_empty
      expect(response.headers["Content-Disposition"]).to eq(%(inline; filename="file.jpg"; filename*=UTF-8''file.jpg))
    end

    it "refuses even a stripping representation on the proxy route, which the stock controller caches publicly" do
      blob = embedded_photo

      get rails_storage_proxy_path(stripping(blob))

      expect(response).to have_http_status(:not_found)
    end

    it "redirects a stripping representation to a neutrally named file" do
      blob = embedded_photo

      get rails_storage_redirect_path(stripping(blob))

      expect(response).to have_http_status(:found)
      expect(URI(response.location).path).to end_with("/file.jpg")
    end
  end

  describe "for a non-image blob a rich text still embeds, from before stored files" do
    def embedded(bytes, filename:, content_type:)
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename:, content_type:)
      create(:document).update!(body: %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
      blob
    end

    def stock_paths(blob)
      variation_key = ActiveStorage::Variation.wrap(resize_to_limit: [ 10, 10 ]).key
      {
        "blob redirect" => rails_storage_redirect_path(blob),
        "blob proxy" => rails_storage_proxy_path(blob),
        "representation redirect" => rails_blob_representation_path(blob.signed_id, variation_key, blob.filename),
        "representation proxy" => rails_blob_representation_proxy_path(blob.signed_id, variation_key, blob.filename)
      }
    end

    def refused_on_every_route?(blob)
      stock_paths(blob).map { |_name, path| get(path) && response.status }.uniq == [ 404 ]
    end

    it "refuses a PDF on every stock route" do
      blob = embedded(fixture_bytes("sample.pdf"), filename: "agenda.pdf", content_type: "application/pdf")

      expect(refused_on_every_route?(blob)).to be(true)
    end

    it "refuses a recording on every stock route" do
      blob = embedded("not really audio", filename: "minutes.mp3", content_type: "audio/mpeg")

      expect(refused_on_every_route?(blob)).to be(true)
    end

    it "refuses a video on every stock route" do
      blob = embedded("not really video", filename: "tour.mp4", content_type: "video/mp4")

      expect(refused_on_every_route?(blob)).to be(true)
    end

    it "refuses a blob with no content type on every stock route" do
      blob = embedded("Minutes", filename: "minutes", content_type: "text/plain")
      blob.update_column(:content_type, nil)

      expect(refused_on_every_route?(blob)).to be(true)
    end

    it "refuses any other type on every stock route" do
      blob = embedded("Minutes", filename: "minutes.txt", content_type: "text/plain")

      expect(refused_on_every_route?(blob)).to be(true)
    end
  end

  describe "for any other blob" do
    it "leaves the blob redirect alone" do
      sign_in(create(:user))

      get rails_storage_redirect_path(other_blob)

      expect(response).to have_http_status(:found)
    end

    it "leaves a PDF that no rich text embeds alone" do
      sign_in(create(:user))
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("sample.pdf")), filename: "agenda.pdf", content_type: "application/pdf")

      get rails_storage_redirect_path(blob)

      expect(response).to have_http_status(:found)
    end

    it "leaves the representation proxy alone" do
      sign_in(create(:user))

      get rails_storage_proxy_path(other_blob.variant(resize_to_limit: [ 8, 8 ]))

      expect(response).to have_http_status(:ok)
    end
  end

  it "refuses a person's photo and its original, even to its owner", :photos do
    owner = create(:user)
    photo = Photo.new(owner: owner)
    photo.image.attach(io: StringIO.new(jpeg_with_location), filename: "stage.jpg", content_type: "image/jpeg")
    photo.save!
    sign_in(owner)

    answers = [ photo.image.blob, photo.image_original.blob ].map do |blob|
      get rails_storage_proxy_path(blob)
      response.status
    end

    expect(answers).to eq([ 404, 404 ])
  end
end
