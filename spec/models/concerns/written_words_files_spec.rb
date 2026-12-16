require "rails_helper"

# Files in a memory's and a comment's words are stored files the part or the comment holds: seen by whoever sees the
# words, and only ever their writer's own. See /docs/developer/memories.
RSpec.describe WrittenWords, "files", :photos, type: :model, community_members: true, taking_part: true, word_files: true do
  def part_of(memory) = memory.resources.first

  describe "taking a file up" do
    it "holds the writer's waiting upload once a new memory is saved, and prepares it" do
      community = lakeside
      ana = member_in(community)
      file = uploaded_into(community, by: ana)

      memory = memory_with_words(community, ana, words_with(file))

      expect(memory).to be_persisted
      expect(file.reload).to have_attributes(holder: part_of(memory), state: "processing")
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(file, file.revision)
      expect(files_named_in(part_of(memory))).to eq([ file ])
    end

    it "holds a comment's upload, and a reflection's" do
      community = lakeside
      memory = community_memory(community, member_in(community))
      cleo = member_in(community)
      on_comment, on_reflection = Array.new(2) { uploaded_into(community, by: cleo) }

      comment = Comment.create!(commentable: memory, author: cleo, words: words_with(on_comment))
      reflecting = Memory::Reflecting.new(memory: memory, writer: cleo)
      reflecting.own_resources_attributes = { "0" => { "kind" => "written_reflection", "words" => words_with(on_reflection) } }
      saved = reflecting.save

      expect(saved).to be(true)
      expect(on_comment.reload.holder).to eq(comment)
      expect(on_reflection.reload.holder).to eq(reflecting.words)
    end

    it "keeps a file still named by an edit, and lets go of one the edit took out" do
      community = lakeside
      ana = member_in(community)
      kept, dropped = Array.new(2) { uploaded_into(community, by: ana) }
      memory = memory_with_words(community, ana, words_with(kept, dropped))

      saved = Memory.find(memory.id).update(own_resources_attributes: { "0" => { id: part_of(memory).id, words: words_with(kept) } })

      expect(saved).to be(true)
      expect(StoredFile.exists?(dropped.id)).to be(false)
      expect(kept.reload.holder).to eq(part_of(memory))
    end

    it "leaves the files alone when something other than the words is saved" do
      community = lakeside
      ana = member_in(community)
      file = uploaded_into(community, by: ana)
      part = part_of(memory_with_words(community, ana, words_with(file)))

      MemoryResource.find(part.id).hide!

      expect(file.reload.holder).to eq(part)
    end

    it "lets the files go with the words" do
      community = lakeside
      ana = member_in(community)
      file = uploaded_into(community, by: ana)
      memory = memory_with_words(community, ana, words_with(file))

      Memory.find(memory.id).destroy!

      expect(StoredFile.exists?(file.id)).to be(false)
    end
  end

  describe "whose file it may be" do
    it "copies the writer's own file out of their other words" do
      community = lakeside
      ana = member_in(community)
      file = uploaded_into(community, by: ana)
      memory_with_words(community, ana, words_with(file))
      finish_preparing(file)

      second = memory_with_words(community, ana, words_with(file))

      expect(second).to be_persisted
      copy = part_of(second).stored_files.sole
      expect(copy).to have_attributes(copied_from: file, uploader: ana)
      expect(files_named_in(part_of(second))).to eq([ copy ])
    end

    it "refuses someone else's file, though the writer can see it, and saves nothing" do
      community = lakeside
      ana = member_in(community)
      ben = member_in(community)
      file = uploaded_into(community, by: ana)
      memory_with_words(community, ana, words_with(file))
      finish_preparing(file)

      refused = memory_with_words(community, ben, words_with(file))

      expect(refused).not_to be_persisted
      expect(part_of(refused).errors).to be_added(:words, :file_not_copyable)
      expect(Memory.where(author: ben)).to be_empty
    end

    it "refuses another person's file from writing that lets any reader copy it" do
      community = lakeside
      ana = member_in(community)
      ben = member_in(community)
      project = create(:project, workspace: community, created_by: ben)
      create(:project_membership, project: project, user: ana)
      document = create(:resource, project: project, created_by: ben, resourceable: create(:document)).resourceable
      file = ready_stored_file(uploader: ben, workspace: community, holder: document)

      refused = memory_with_words(community, ana, words_with(file))

      expect(refused).not_to be_persisted
      expect(part_of(refused).errors).to be_added(:words, :file_not_copyable)
    end

    it "drops someone else's upload that no words hold, and leaves it theirs" do
      community = lakeside
      file = uploaded_into(community, by: member_in(community))

      memory = memory_with_words(community, member_in(community), words_with(file))

      expect(memory).to be_persisted
      expect(part_of(memory).words.body.to_html).not_to include("action-text-attachment")
      expect(file.reload).to have_attributes(holder: nil, state: "waiting")
    end

    it "saves nothing of a new memory, and says why, when a file can't be taken up after all" do
      community = lakeside
      ana = member_in(community)
      file = uploaded_into(community, by: ana)
      memory_with_words(community, ana, words_with(file))

      refused = memory_with_words(community, ana, words_with(file))

      expect(part_of(refused).errors).to be_added(:words, :file_not_ready)
      expect(refused).not_to be_persisted
      expect(Memory.where(author: ana).count).to eq(1)
    end
  end

  describe "who sees it" do
    it "is whoever sees the words" do
      community = lakeside
      ana = member_in(community)
      ben = member_in(community)
      outsider = create(:user)
      shared, private_one = Array.new(2) { uploaded_into(community, by: ana) }
      memory_with_words(community, ana, words_with(shared))
      memory_with_words(community, ana, words_with(private_one), visibility: "only_me")

      seen = [ ana, ben, outsider ].map { |person| [ shared, private_one ].map { |file| file.reload.visible_to?(person) } }

      expect(seen).to eq([ [ true, true ], [ true, false ], [ false, false ] ])
    end

    it "is nobody but the writer once moderation hides the words, and the admin with the open item" do
      community = lakeside
      pat = person_in(community, "Pat", "Lind", :admin)
      sam = person_in(community, "Sam", "Hale", :admin)
      ana = member_in(community)
      ben = member_in(community)
      file = uploaded_into(community, by: ana)
      part = part_of(memory_with_words(community, ana, words_with(file)))
      flag = flag_on(part, by: ben)
      flag.hide_now!(by: sam)

      while_open = [ ana, ben, pat ].map { |person| file.reload.visible_to?(person) }
      flag.resolve!("removed", by: sam)

      expect(while_open).to eq([ true, false, true ])
      expect(file.reload.visible_to?(pat)).to be(false)
    end

    it "gives the original to its uploader alone, and not while moderation hides the words" do
      community = lakeside
      ana = member_in(community)
      ben = member_in(community)
      file = uploaded_into(community, by: ana)
      part = part_of(memory_with_words(community, ana, words_with(file)))

      before_hiding = [ ana, ben ].map { |person| file.reload.original_for?(person) }
      part.hide!

      expect(before_hiding).to eq([ true, false ])
      expect(StoredFile.find(file.id).original_for?(ana)).to be(false)
    end
  end

  describe "keeping a reflection as one's own memory" do
    def reflection_with(files, community:, writer:)
      memory = community_memory(community, member_in(community))
      reflection = MemoryResource.create!(memory: memory, contributor: writer, kind: "written_reflection", words: words_with(*files))
      yield if block_given?
      memory.discard!
      MemoryResource.find(reflection.id)
    end

    it "brings its files along as copies" do
      community = lakeside
      cleo = member_in(community)
      file = uploaded_into(community, by: cleo)
      reflection = reflection_with([ file ], community: community, writer: cleo) { finish_preparing(file) }

      kept = reflection.keep_as_memory!

      expect(part_of(kept).stored_files.sole.copied_from).to eq(file)
    end

    it "brings a file whose original was removed, from the cleaned one" do
      community = lakeside
      cleo = member_in(community)
      file = uploaded_into(community, by: cleo)
      reflection = reflection_with([ file ], community: community, writer: cleo) { finish_preparing(file).remove_original! }

      kept = reflection.keep_as_memory!

      expect(part_of(kept).stored_files.sole).to have_attributes(uploader: cleo, state: "processing")
      expect(files_named_in(part_of(kept))).to eq(part_of(kept).stored_files.to_a)
    end

    it "waits while a file is still being prepared, and leaves out one that couldn't be" do
      community = lakeside
      cleo = member_in(community)
      file = uploaded_into(community, by: cleo)
      reflection = reflection_with([ file ], community: community, writer: cleo)

      expect { reflection.keep_as_memory! }.to raise_error(MemoryResource::Keeping::FilesNotReady)
      file.reload.update_columns(state: "failed", failure: "not_allowed")
      kept = MemoryResource.find(reflection.id).keep_as_memory!

      expect(part_of(kept).body).to eq("The dock.")
      expect(part_of(kept).stored_files).to be_empty
    end
  end

  describe "files from before stored files" do
    def older_words(community, author, blob) = part_of(memory_with_words(community, author, "<p>The dock.</p>")).tap do |part|
      part.rich_text_words.update!(body: words_with(blob))
    end

    it "are moved onto the words that hold them, with their uploader, by the daily job" do
      community = lakeside
      ana = member_in(community)
      part = older_words(community, ana, older_upload(by: ana))

      perform_enqueued_jobs(only: StoredFile::ProcessJob) { StoredFile::RehomeJob.perform_now }
      StoredFile::RehomeJob.perform_now

      file = part.stored_files.reload.sole
      expect(file).to have_attributes(uploader: ana, workspace: community, state: "ready")
      expect(files_named_in(part)).to eq([ file ])
    end

    it "are kept, and moved, by an edit of the words" do
      community = lakeside
      ana = member_in(community)
      blob = older_upload(by: ana)
      part = older_words(community, ana, blob)

      saved = MemoryResource.find(part.id).update(words: words_with(blob, text: "The old dock."))

      expect(saved).to be(true)
      expect(files_named_in(part)).to eq([ blob ])
      expect(part.stored_files.reload.sole.uploader).to eq(ana)
    end

    it "stay refused in anyone else's words" do
      community = lakeside
      ana = member_in(community)

      refused = memory_with_words(community, member_in(community), words_with(older_upload(by: ana)))

      expect(refused).not_to be_persisted
      expect(part_of(refused).errors).to be_added(:words, :attachment)
    end
  end

  it "gives up every original its uploader had once their account is deleted, and keeps the cleaned file" do
    community = lakeside
    owner_in(community)
    ana = member_in(community)
    file = uploaded_into(community, by: ana)
    memory_with_words(community, ana, words_with(file))
    finish_preparing(file)
    ana.request_deletion!

    ana.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute)

    expect(file.reload).to have_attributes(state: "ready", original_removed?: true)
    expect(file.file).to be_attached
    expect(file.original).not_to be_attached
  end
end
