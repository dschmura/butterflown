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
    upload.seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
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

  it "says a file its holder holds outside the written field can't be reused, as a fork's holder would hold a logo" do
    project = create(:project)
    logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: define_memo.create!)
    document = create(:resource, project:).resourceable

    document.write(node_naming(logo), by: project.created_by, workspace: project.workspace)

    expect(document.errors.details[:body]).to eq([ { error: :file_not_copyable } ])
    expect(document.stored_files).to be_empty
  end

  it "says a file can't be reused when its holder names a field it never declared as rich text" do
    undeclared = stub_const("Undeclared", Class.new(ApplicationRecord) do
      self.table_name = "documents"
      include WritesRichTextFiles

      writes_rich_text_files :notes
    end)
    project = create(:project)
    figure = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: undeclared.create!)
    document = create(:resource, project:).resourceable

    document.write(node_naming(figure), by: project.created_by, workspace: project.workspace)

    expect(document.errors.details[:body]).to eq([ { error: :file_not_copyable } ])
    expect(document.stored_files).to be_empty
  end

  it "releases only the files its written field named, never one its holder holds outside it" do
    memo = define_memo.create!
    project = create(:project)
    logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo)
    upload = create(:stored_file, uploader: project.created_by, workspace: project.workspace)
    upload.seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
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

  it "finds no file in a saved text that has no body" do
    memo = define_memo.create!(notes: nil)
    logo = ready_stored_file(workspace: create(:project).workspace, holder: memo)

    in_text = memo.stored_file_in_rich_text?(logo)

    expect(in_text).to be(false)
  end

  it "writes over a saved text that has no body, and keeps the file its holder holds outside it" do
    memo = define_memo.create!(notes: nil)
    project = create(:project)
    logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo)

    written = memo.write("<p>Agenda</p>", by: project.created_by, workspace: project.workspace)

    expect(written.errors.details).to be_empty
    expect(memo.reload.notes.to_plain_text).to eq("Agenda")
    expect(logo.reload.holder).to eq(memo)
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

  it "says a project's logo can't be reused, and a user's own avatar, which has no workspace, comes from another one" do
    project = create(:project)
    user = project.created_by
    logo = project.upload_logo!(StringIO.new(fixture_bytes("gps.jpg")), by: user)
    picture = fixture_file_upload("stored_files/gps.jpg", "image/jpeg")
    user.identity.apply(image: picture, image_original: picture)
    avatar = user.stored_files.sole
    document = create(:resource, project:).resourceable

    refused = [ logo, avatar ].map do |pasted|
      Document.find(document.id).write(node_naming(pasted), by: user, workspace: project.workspace)
    end

    expect(refused.map { it.errors.details[:body] }).to eq([ [ { error: :file_not_copyable } ], [ { error: :file_from_another_workspace } ] ])
    expect(document.stored_files).to be_empty
  end

  describe "a holder that decides who may copy its files" do
    # A model of a fork's own that every signed-in user may read, with its own answer to who may copy.
    def define_post(&copyable)
      stub_const("Post", Class.new(ApplicationRecord) do
        self.table_name = "documents"
        include WritesRichTextFiles

        has_rich_text :body
        writes_rich_text_files :body
        define_method(:stored_file_visible_to?) { |_user, _stored_file| true }
        define_method(:stored_file_copyable_by?, &copyable)
      end)
    end

    def post_figure(project, uploader: create(:user), **attributes)
      ready_stored_file(uploader:, workspace: project.workspace, holder: Post.create!, **attributes)
    end

    it "copies for the uploader alone, and tells another reader nothing about who that is" do
      define_post { |user, stored_file| user == stored_file.uploader }
      project = create(:project)
      uploader = create(:user, first_name: "Wilhelmina", last_name: "Oakhurst")
      figure = post_figure(project, uploader:)
      own, other = Array.new(2) { create(:resource, project:).resourceable }

      own.write(node_naming(figure), by: uploader, workspace: project.workspace)
      other.write(node_naming(figure), by: project.created_by, workspace: project.workspace)

      expect(own.errors).to be_empty
      expect(own.stored_files.sole.copied_from).to eq(figure)
      expect(other.errors.details[:body]).to eq([ { error: :file_not_copyable } ])
      expect(other.errors.messages_for(:body)).to eq([ "A file you added can't be reused here. Remove it, or upload your own copy, then save again." ])
      expect(other.stored_files).to be_empty
    end

    it "claims nothing and spends none of the writer's new files when it refuses a copy" do
      define_post { |user, stored_file| user == stored_file.uploader }
      project = create(:project)
      writer = project.created_by
      refused, allowed = post_figure(project), post_figure(project, uploader: writer)
      upload = create(:stored_file, uploader: writer, workspace: project.workspace)
      document = create(:resource, project:).resourceable
      allow(StoredFile::NewFileBudget).to receive(:spend).and_call_original

      document.write([ refused, allowed, upload ].map { node_naming(it) }.join, by: writer, workspace: project.workspace)

      expect(document.errors.details[:body]).to eq([ { error: :file_not_copyable } ])
      expect(document.reload.body.to_plain_text).to eq("Default content")
      expect(document.stored_files).to be_empty
      expect(upload.reload).to have_attributes(holder: nil, state: "waiting")
      expect(StoredFile::NewFileBudget).not_to have_received(:spend)
    end

    it "still refuses a file the writer can't see, when the holder lets everyone copy" do
      define_post { |_user, _stored_file| true }
      Post.define_method(:stored_file_visible_to?) { |_user, _stored_file| false }
      project = create(:project)
      document = create(:resource, project:).resourceable

      document.write(node_naming(post_figure(project)), by: project.created_by, workspace: project.workspace)

      expect(document.errors.details[:body]).to eq([ { error: :file_not_visible } ])
      expect(document.stored_files).to be_empty
    end

    it "still refuses another file's child, such as a hidden cover, when the holder lets everyone copy" do
      define_post { |_user, _stored_file| true }
      project = create(:project)
      recording = post_figure(project)
      cover = ready_stored_file(uploader: recording.uploader, workspace: project.workspace, holder: recording.holder, parent: recording, slot: "cover")
      document = create(:resource, project:).resourceable

      document.write(node_naming(cover), by: project.created_by, workspace: project.workspace)

      expect(document.errors.details[:body]).to eq([ { error: :file_not_visible } ])
      expect(document.stored_files).to be_empty
    end

    it "never tells someone who may not copy a file that its original was removed" do
      define_post { |user, stored_file| user == stored_file.uploader }
      project = create(:project)
      figure = post_figure(project)
      figure.remove_original!
      documents = Array.new(2) { create(:resource, project:).resourceable }

      documents.zip([ project.created_by, figure.uploader ]) { |document, by| document.write(node_naming(figure), by:, workspace: project.workspace) }

      expect(documents.map { it.errors.details[:body] }).to eq([ [ { error: :file_not_copyable } ], [ { error: :file_original_removed } ] ])
    end

    it "keeps the figures it holds itself, even when it lets nobody copy" do
      define_post { |_user, _stored_file| false }
      project = create(:project)
      figure = post_figure(project)
      post = figure.holder
      post.update!(body: node_naming(figure))

      post.write("<p>Edited</p>#{node_naming(figure)}", by: project.created_by, workspace: project.workspace)

      expect(post.errors).to be_empty
      expect(post.stored_files.reload).to eq([ figure ])
      expect(stored_nodes(post).sole["sgid"]).to eq(figure.attachable_sgid)
    end

    it "loads the uploaders its answer reads in one query, however many files are pasted" do
      define_post { |user, stored_file| user == stored_file.uploader }
      project = create(:project)
      figures = Array.new(3) { post_figure(project) }
      document = create(:resource, project:).resourceable

      queries = count_selects_touching('FROM "users"') do
        document.write(figures.map { node_naming(it) }.join, by: project.created_by, workspace: project.workspace)
      end

      expect(document.errors.details[:body]).to eq([ { error: :file_not_copyable } ])
      expect(queries).to eq(1)
    end
  end

  describe "an encrypted rich text" do
    def define_diary
      stub_const("Diary", Class.new(ApplicationRecord) do
        self.table_name = "documents"
        include WritesRichTextFiles

        has_rich_text :words, encrypted: true
        writes_rich_text_files :words
      end)
    end

    def write_upload(holder, project)
      upload = create(:stored_file, uploader: project.created_by, workspace: project.workspace)
      upload.seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
      holder.write(node_naming(upload), by: project.created_by, workspace: project.workspace)
      upload
    end

    it "knows the file its saved text names, and no other file its holder holds" do
      diary = define_diary.create!
      project = create(:project)
      named = write_upload(diary, project)
      logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: diary)

      answers = [ named, logo ].map { Diary.find(diary.id).stored_file_in_rich_text?(it) }

      expect(answers).to eq([ true, false ])
      expect(diary.words.encrypted_attribute?(:body)).to be(true)
    end

    it "keeps its file when the same text is saved again" do
      diary = define_diary.create!
      project = create(:project)
      upload = write_upload(diary, project)

      written = Diary.find(diary.id).write(node_naming(upload), by: project.created_by, workspace: project.workspace)

      expect(written.errors.details).to be_empty
      expect(upload.reload.holder).to eq(diary)
      expect(Diary.find(diary.id).words.body.fragment.find_all("action-text-attachment").sole["sgid"]).to eq(upload.attachable_sgid)
    end

    it "releases its file when the text is saved without it" do
      diary = define_diary.create!
      project = create(:project)
      upload = write_upload(diary, project)

      written = Diary.find(diary.id).write("<p>No figures now</p>", by: project.created_by, workspace: project.workspace)

      expect(written.errors.details).to be_empty
      expect(StoredFile.exists?(upload.id)).to be(false)
    end

    it "lets another holder copy a file it names" do
      diary = define_diary.create!
      project = create(:project)
      source = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: diary)
      diary.update!(words: node_naming(source))
      document = create(:resource, project:).resourceable

      written = document.write(node_naming(source), by: project.created_by, workspace: project.workspace)

      expect(written.errors.details).to be_empty
      expect(document.stored_files.sole.copied_from).to eq(source)
    end

    it "refuses a file its holder holds outside the saved text, even once the posted text is assigned" do
      diary = define_diary.create!(words: "<p>Agenda</p>")
      project = create(:project)
      logo = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: diary)
      diary.words = node_naming(logo)

      diary.write(node_naming(logo), by: project.created_by, workspace: project.workspace)

      expect(diary.errors.details).to eq(words: [ { error: :file_not_visible } ])
      expect(Diary.find(diary.id).words.to_plain_text).to eq("Agenda")
    end

    it "refuses a blob its saved text does not embed, as pasted" do
      diary = define_diary.create!(words: "<p>Agenda</p>")
      project = create(:project)
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "chart.jpg", content_type: "image/jpeg")

      diary.write(ActionText::Attachment.from_attachable(blob).to_html, by: project.created_by, workspace: project.workspace)

      expect(diary.errors.details).to eq(words: [ { error: :file_pasted } ])
      expect(Diary.find(diary.id).words.to_plain_text).to eq("Agenda")
    end

    it "keeps its file when a fork's own rich text class encrypts the text with a key of its own" do
      stub_const("DiaryText", Class.new(ActionText::RichText)).encrypts(:body, key: "a key only diaries use")
      diary = define_diary.tap do |holder_class|
        holder_class.has_one :rich_text_words, -> { where(name: "words") }, class_name: "DiaryText", as: :record, inverse_of: :record, autosave: true, dependent: :destroy
      end.create!
      project = create(:project)
      upload = write_upload(diary, project)

      written = Diary.find(diary.id).write(node_naming(upload), by: project.created_by, workspace: project.workspace)

      expect(written.errors.details).to be_empty
      expect(upload.reload.holder).to eq(diary)
    end
  end

  it "refuses a file whose holder is gone, even to its uploader" do
    project = create(:project)
    memo = define_memo.create!
    orphan = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: memo)
    memo.delete
    document = create(:resource, project:).resourceable

    document.write(node_naming(orphan), by: project.created_by, workspace: project.workspace)

    expect(document.errors.details[:body]).to eq([ { error: :file_not_visible } ])
    expect(document.stored_files).to be_empty
  end

  it "refuses a file held by a model that never says who may see or copy it" do
    silent = stub_const("Silent", Class.new(ApplicationRecord) { self.table_name = "documents" })
    sighted = stub_const("Sighted", Class.new(ApplicationRecord) do
      self.table_name = "documents"
      define_method(:stored_file_visible_to?) { |_user, _stored_file| true }
    end)
    project = create(:project)
    files = [ silent, sighted ].map do |holder_class|
      ready_stored_file(uploader: project.created_by, workspace: project.workspace).tap { it.update_columns(holder_type: holder_class.name, holder_id: holder_class.create!.id) }
    end
    document = create(:resource, project:).resourceable

    refused = files.map { Document.find(document.id).write(node_naming(it), by: project.created_by, workspace: project.workspace) }

    expect(refused.map { it.errors.details[:body] }).to eq([ [ { error: :file_not_visible } ], [ { error: :file_not_copyable } ] ])
    expect(document.stored_files).to be_empty
  end
end
