class Memory
  # A community's photos, and the pictures, video, sound and PDFs in its memories' words or beside them, as one viewer
  # sees them, together under the memory each is on. What is behind a content warning waits there. See /docs/developer/browsing.
  class Gallery
    Group = Data.define(:memory, :description, :photos, :files) do
      def size = photos.size + files.size

      # The first so many, photos before files.
      def first(number) = [ *photos, *files ].first(number)
    end

    # A file in the words or beside them, with what is said of it, and a video's still once there is one.
    WordFile = Data.define(:stored_file, :alt, :caption, :still)

    KINDS = %w[image video audio pdf].freeze

    # Its own warning, or one on anything its contributor or the memory's author put beside it.
    BEHIND_A_WARNING = <<~SQL.squish
      EXISTS (SELECT 1 FROM memory_resources AS beside
              WHERE beside.memory_id = memory_resources.memory_id
                AND beside.contributor_id IN (memory_resources.contributor_id, memories.author_id)
                AND beside.content_warning IS NOT NULL AND beside.content_warning <> '')
    SQL

    # The memory's own author is settled by hiding_authors_blocked_by, which keeps an anonymous one from being told apart.
    BY_SOMEONE_BLOCKED = "memory_resources.contributor_id <> memories.author_id AND memory_resources.contributor_id IN (?)".freeze

    # A reflection's photos leave with its words, as on the memory's page: only the words are hidden, by whoever hides it.
    WITH_ITS_REFLECTION = <<~SQL.squish
      memory_resources.contributor_id = memories.author_id
      OR EXISTS (SELECT 1 FROM memory_resources AS reflections
                 WHERE reflections.memory_id = memory_resources.memory_id
                   AND reflections.contributor_id = memory_resources.contributor_id
                   AND reflections.id IN (:written))
    SQL

    # With every one of the tags, shared by the person or naming them, as on their own page, and from those years.
    def initialize(community, viewer:, tags: [], person: nil, years: nil)
      @community = community
      @viewer = viewer
      @tags = tags
      @person = person
      @years = years
    end

    # The memories with something to show, the newest first.
    def memories
      found = Memory.browse_for(@viewer, tags: @tags).hiding_authors_blocked_by(@viewer).where(workspace: @community)
        .merge(Memory.where(id: photos.select(:memory_id)).or(Memory.where(id: parts_with_files.select(:memory_id))))
      found = found.where(id: Memory.featuring(@person, viewer: @viewer).select(:id)) if @person
      found = found.happening_in(@years, viewer: @viewer) if @years
      found.order(created_at: :desc, id: :desc)
    end

    # One page of them, each with its photos in their author's order, then those on its reflections, then files.
    def groups(page)
      page = page.to_a
      descriptions = Memory.describe_for(@viewer, page)
      shown = photos.where(memory_id: page.map(&:id)).to_a
      ActiveRecord::Associations::Preloader.new(records: shown, associations: Photo::ON_A_MEMORY).call if shown.any?
      by_memory = shown.select(&:ready_to_serve?).group_by(&:memory_id)
      in_words = files_on(page)
      page.filter_map do |memory|
        found, held = by_memory.fetch(memory.id, []), in_words.fetch(memory.id, [])
        next if found.empty? && held.empty?

        ordered = found.sort_by { |photo| [ photo.contributor_id == memory.author_id ? 0 : photo.contributor_id, *photo.place_in_order ] }
        Group.new(memory: memory, description: descriptions[memory.id], photos: ordered, files: held)
      end
    end

    # The years to choose from, whatever is chosen.
    def years_offered = Memory.visible_to(@viewer).hiding_authors_blocked_by(@viewer).where(workspace: @community).years_shown_to(@viewer)

    private

    def photos = in_the_open.kind_photo

    def not_photos = in_the_open.not_kind_photo

    # Ready ones a part holds itself: a video's still and a recording's cover belong to the recording.
    def files = StoredFile.where(state: "ready", kind: KINDS, parent_id: nil, holder_type: MemoryResource.polymorphic_name)

    def parts_with_files = not_photos.where(files.where("stored_files.holder_id = memory_resources.id").arel.exists)

    def files_on(page)
      held = files.where(holder_id: not_photos.where(memory_id: page.map(&:id)).select(:id)).order(:id).to_a
      return {} if held.empty?

      parts = MemoryResource.visible_to(@viewer).where(id: held.map(&:holder_id).uniq).with_rich_text_words.index_by(&:id)
      said = parts.transform_values(&:word_file_descriptions)
      stills = StoredFile.where(parent_id: held.map(&:id), slot: "poster", state: "ready").order(:id).reverse.index_by(&:parent_id)
      held.group_by { |file| parts.fetch(file.holder_id).memory_id }.transform_values do |files|
        files.map { |file| WordFile.new(stored_file: file, still: stills[file.id], **said.fetch(file.holder_id).fetch(file.id, { alt: nil, caption: nil })) }
      end
    end

    def in_the_open
      # As a query, not a list: SQL reads "not in an empty list" as nothing at all.
      blocked = Block.where(blocker: @viewer).covering(@community).select(:blocked_id)
      MemoryResource.visible_to(@viewer).joins(:memory).where(memories: { workspace_id: @community.id })
        .where(WITH_ITS_REFLECTION, written: MemoryResource.visible_to(@viewer).kind_written_reflection.select(:id))
        .where.not(BEHIND_A_WARNING).where.not(BY_SOMEONE_BLOCKED, blocked)
    end
  end
end
