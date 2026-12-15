require "rails_helper"

RSpec.describe StoredFile do
  def attach_blob_as(stored_file, name, blob)
    stored_file.public_send(name).attach(blob)
    stored_file.save!
  end

  it "refuses a kind outside the list at the database" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:kind, "video") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses a state outside the list at the database" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:state, "lost") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses half a holder at the database" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:holder_type, "Project") }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses half a holder at the database, the other way round" do
    stored_file = create(:stored_file)

    expect { stored_file.update_column(:holder_id, 1) }.to raise_error(ActiveRecord::StatementInvalid)
  end

  it "refuses a blob already backing another stored file" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "file.png", content_type: "image/png")
    attach_blob_as(create(:stored_file), :file, blob)

    expect { attach_blob_as(create(:stored_file), :file, blob) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "keeps details encrypted at rest and readable through the model" do
    stored_file = create(:stored_file, details: { "GPSLatitude" => 42.1 })

    raw = described_class.connection.select_value("SELECT details FROM stored_files WHERE id = #{stored_file.id}")

    expect(raw).not_to include("GPSLatitude")
    expect(stored_file.reload.details).to eq({ "GPSLatitude" => 42.1 })
  end

  it "keeps the description encrypted at rest" do
    stored_file = create(:stored_file, description: "A secret caption")

    raw = described_class.connection.select_value("SELECT description FROM stored_files WHERE id = #{stored_file.id}")

    expect(raw).not_to include("secret caption")
    expect(stored_file.reload.description).to eq("A secret caption")
  end

  it "an unclaimed file belongs to its uploader" do
    stored_file = create(:stored_file)
    other = create(:user)

    expect(stored_file.owner).to eq(stored_file.uploader)
    expect(stored_file.visible_to?(stored_file.uploader)).to be(true)
    expect(stored_file.visible_to?(other)).to be(false)
    expect(stored_file.original_for?(stored_file.uploader)).to be(true)
    expect(stored_file.original_for?(other)).to be(false)
  end

  it "asks its holder who owns it and who may see it" do
    workspace = create(:workspace)
    member = add_member(workspace)
    stored_file = create(:stored_file, holder: workspace, workspace: workspace)

    expect(stored_file.visible_to?(member.user)).to be(true)
    expect(stored_file.visible_to?(create(:user))).to be(false)
    expect(stored_file.owner).to eq(stored_file.uploader)
  end

  it "hides every detail until its owner shows it" do
    stored_file = create(:stored_file, details: { "taken_at" => "2024-06-15T14:30:00+02:00", "title" => "Harbour" })

    expect(stored_file.shown_details_hash).to eq({})

    stored_file.show_detail!("taken_at", by: stored_file.owner)

    expect(stored_file.reload.shown_details_hash).to eq("taken_at" => "2024-06-15T14:30:00+02:00")
  end

  it "hides a detail again when its owner hides it" do
    stored_file = create(:stored_file, details: { "title" => "Harbour" })
    stored_file.show_detail!("title", by: stored_file.owner)

    stored_file.hide_detail!("title", by: stored_file.owner)

    expect(stored_file.reload.shown_details_hash).to eq({})
  end

  it "refuses to show or hide a detail for anyone but the owner" do
    stored_file = create(:stored_file, details: { "title" => "Harbour" })
    other = create(:user)

    expect { stored_file.show_detail!("title", by: other) }.to raise_error(described_class::NotOwner)
    expect { stored_file.hide_detail!("title", by: other) }.to raise_error(described_class::NotOwner)
    expect(stored_file.reload.shown_details).to eq([])
  end

  it "refuses to show a detail it has no field for" do
    stored_file = create(:stored_file, details: { "make" => "TestCam" })

    expect { stored_file.show_detail!("make", by: stored_file.owner) }.to raise_error(ArgumentError)
    expect(stored_file.reload.shown_details).to eq([])
  end

  it "shows nothing when it has no details" do
    stored_file = create(:stored_file)

    expect(stored_file.shown_details_hash).to eq({})
  end

  it "refuses an upload outside the allowed types" do
    stored_file = create(:stored_file)
    stored_file.upload.attach(io: StringIO.new("x"), filename: "upload", content_type: "text/html")

    expect(stored_file).not_to be_valid
    expect(stored_file.errors.where(:upload)).to be_present
  end

  it "refuses to delete a user who uploaded a file, naming it" do
    stored_file = create(:stored_file, holder: create(:workspace))
    uploader = stored_file.uploader

    expect(uploader.destroy).to be(false)
    expect(uploader.errors.full_messages.join).to include("stored files")
    expect(described_class.exists?(stored_file.id)).to be(true)
  end

  it "deletes a user whose only stored file is their own avatar" do
    user = create(:user)
    create(:stored_file, holder: user, uploader: user)

    expect(user.destroy).to be_truthy
  end
end
