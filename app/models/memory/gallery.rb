class Memory
  # A community's photos as one viewer sees them, together under the memory each is on. A photo behind a content
  # warning waits on its memory's page. See /docs/developer/browsing.
  class Gallery
    Group = Data.define(:memory, :description, :photos)

    # Its own warning, or one on anything its contributor or the memory's author put beside it.
    BEHIND_A_WARNING = <<~SQL.squish
      EXISTS (SELECT 1 FROM memory_resources AS beside
              WHERE beside.memory_id = memory_resources.memory_id
                AND beside.contributor_id IN (memory_resources.contributor_id, memories.author_id)
                AND beside.content_warning IS NOT NULL AND beside.content_warning <> '')
    SQL

    # The memory's own author is settled by hiding_authors_blocked_by, which keeps an anonymous one from being told apart.
    BY_SOMEONE_BLOCKED = "memory_resources.contributor_id <> memories.author_id AND memory_resources.contributor_id IN (?)".freeze

    # With every one of the tags, and shared by the person or naming them, as on their own page.
    def initialize(community, viewer:, tags: [], person: nil)
      @community = community
      @viewer = viewer
      @tags = tags
      @person = person
    end

    # The memories with a photo to show, the newest first.
    def memories
      found = Memory.browse_for(@viewer, tags: @tags).hiding_authors_blocked_by(@viewer).where(workspace: @community, id: photos.select(:memory_id))
      found = found.where(id: Memory.featuring(@person, viewer: @viewer).select(:id)) if @person
      found.order(created_at: :desc, id: :desc)
    end

    # One page of them, each with its photos in their author's order, then those on its reflections.
    def groups(page)
      page = page.to_a
      descriptions = Memory.describe_for(@viewer, page)
      shown = photos.where(memory_id: page.map(&:id)).to_a
      ActiveRecord::Associations::Preloader.new(records: shown, associations: Photo::ON_A_MEMORY).call if shown.any?
      by_memory = shown.select(&:ready_to_serve?).group_by(&:memory_id)
      page.filter_map do |memory|
        found = by_memory[memory.id] or next
        ordered = found.sort_by { |photo| [ photo.contributor_id == memory.author_id ? 0 : photo.contributor_id, *photo.place_in_order ] }
        Group.new(memory: memory, description: descriptions[memory.id], photos: ordered)
      end
    end

    private

    def photos
      # As a query, not a list: SQL reads "not in an empty list" as nothing at all.
      blocked = Block.where(blocker: @viewer).covering(@community).select(:blocked_id)
      MemoryResource.visible_to(@viewer).kind_photo.joins(:memory).where(memories: { workspace_id: @community.id })
        .where.not(BEHIND_A_WARNING).where.not(BY_SOMEONE_BLOCKED, blocked)
    end
  end
end
