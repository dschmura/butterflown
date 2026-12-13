require "rails_helper"

RSpec.describe WritesRichTextFiles do
  include StoredFileFixtures

  # A holder whose rich text is not called body, over the documents table so no migration is needed.
  def define_memo
    stub_const("Memo", Class.new(ApplicationRecord) do
      self.table_name = "documents"
      include HoldsFiles
      include WritesRichTextFiles

      has_rich_text :notes
      has_rich_text :summary
      writes_rich_text_files :notes
    end)
  end

  def node_naming(stored_file) = %(<action-text-attachment sgid="#{stored_file.attachable_sgid}" content-type="image/jpeg" url="/files/preview" filename="chart.jpg" filesize="2048" alt="A chart"></action-text-attachment>)

  it "claims the writer's upload into the field its holder names, and keeps it on the next save" do
    memo = define_memo.create!
    project = create(:project)
    upload = create(:stored_file, uploader: project.created_by, workspace: project.workspace)
    upload.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")
    html = "<p>Agenda</p>#{node_naming(upload)}"

    memo.write(html, by: project.created_by, workspace: project.workspace)
    written = memo.reload.write(html, by: project.created_by, workspace: project.workspace)

    expect(written.errors).to be_empty
    expect(upload.reload).to have_attributes(holder: memo, state: "processing")
    expect(memo.reload.notes.body.fragment.find_all("action-text-attachment").sole.to_h).to eq(
      "sgid" => upload.attachable_sgid, "content-type" => "image/jpeg", "alt" => "A chart"
    )
  end

  it "refuses on the field its holder names" do
    memo = define_memo.create!
    project = create(:project)
    other_workspace = create(:workspace)
    elsewhere = ready_stored_file(workspace: other_workspace, holder: create(:resource, project: create(:project, workspace: other_workspace)).resourceable)

    memo.write(node_naming(elsewhere), by: project.created_by, workspace: project.workspace)

    expect(memo.errors.details).to eq(notes: [ { error: :file_from_another_workspace } ])
  end

  it "refuses a blob only its holder's other rich text embeds, as pasted into the field it writes" do
    memo = define_memo.create!
    project = create(:project)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "chart.jpg", content_type: "image/jpeg")
    node = ActionText::Attachment.from_attachable(blob).to_html
    memo.update!(summary: node)

    memo.write("<p>Agenda</p>#{node}", by: project.created_by, workspace: project.workspace)

    expect(memo.errors.details).to eq(notes: [ { error: :file_pasted } ])
    expect(memo.reload.notes.to_plain_text).to be_empty
  end

  it "copies a file another holder's written field names, when the writer may see it" do
    project = create(:project)
    memo = define_memo.create!
    source = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo)
    memo.update!(notes: node_naming(source))
    document = create(:resource, project:).resourceable

    written = document.write(node_naming(source), by: project.created_by, workspace: project.workspace)

    expect(written.errors).to be_empty
    expect(document.stored_files.sole).to have_attributes(uploader: project.created_by, state: "processing")
    expect(stored_nodes(document).sole["sgid"]).to eq(document.stored_files.sole.attachable_sgid)
  end

  it "never copies a file its holder holds outside the written field, as a fork's holder would hold a logo" do
    project = create(:project)
    logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: define_memo.create!)
    document = create(:resource, project:).resourceable

    document.write(node_naming(logo), by: project.created_by, workspace: project.workspace)

    expect(document.errors.details[:body]).to eq([ { error: :file_not_visible } ])
    expect(document.stored_files).to be_empty
  end

  it "releases only the files its written field named, never one its holder holds outside it" do
    memo = define_memo.create!
    project = create(:project)
    logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo)
    upload = create(:stored_file, uploader: project.created_by, workspace: project.workspace)
    upload.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")
    memo.write(node_naming(upload), by: project.created_by, workspace: project.workspace)

    written = memo.reload.write("<p>No figures now</p>", by: project.created_by, workspace: project.workspace)

    expect(written.errors).to be_empty
    expect(StoredFile.exists?(upload.id)).to be(false)
    expect(logo.reload.holder).to eq(memo)
  end

  it "keeps a slot's file and its children whatever the field names, even when its holder answers for every file it holds" do
    memo = stub_const("Memo", Class.new(ApplicationRecord) do
      self.table_name = "documents"
      include WritesRichTextFiles

      has_rich_text :notes
      writes_rich_text_files :notes
      holds_file :cover, kinds: %i[image]
      define_method(:stored_file_in_rich_text?) { |_stored_file| true }
    end).create!
    project = create(:project)
    cover = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo, slot: "cover")
    caption = create(:stored_file, parent: cover, workspace: project.workspace)

    written = memo.write("<p>just text</p>", by: project.created_by, workspace: project.workspace)

    expect(written.errors).to be_empty
    expect(StoredFile.where(id: [ cover.id, caption.id ]).count).to eq(2)
  end

  it "refuses a file its holder holds outside the written field when it is posted there, so no later save releases it" do
    memo = define_memo.create!
    project = create(:project)
    other_field_file = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo)
    memo.update!(summary: node_naming(other_field_file))

    memo.write(node_naming(other_field_file), by: project.created_by, workspace: project.workspace)

    expect(memo.errors.details).to eq(notes: [ { error: :file_not_visible } ])
    expect(memo.reload.notes.to_plain_text).to be_empty
  end

  it "names the missing call when a holder includes the concern but names no rich text" do
    draft = stub_const("Draft", Class.new(ApplicationRecord) do
      self.table_name = "documents"
      include HoldsFiles
      include WritesRichTextFiles
    end).new
    project = create(:project)

    expect { draft.write("<p>Plans</p>", by: project.created_by, workspace: project.workspace) }
      .to raise_error(NotImplementedError, /Draft .* writes_rich_text_files/)
  end

  it "refuses a user's avatar original even to that user, since no rich text holds it" do
    project = create(:project)
    user = project.created_by
    avatar = ready_stored_file(uploader: user, workspace: project.workspace, holder: user)
    document = create(:resource, project:).resourceable

    document.write(node_naming(avatar), by: user, workspace: project.workspace)

    expect(document.errors.details[:body]).to eq([ { error: :file_not_visible } ])
    expect(document.stored_files).to be_empty
  end
end
