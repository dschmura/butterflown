class Memory
  # One page of a community's feed as one viewer sees it: each memory with the author's own words and cover
  # that viewer may see, and how many reflections and comments it has. See /docs/developer/screens.
  class Feed
    Entry = Data.define(:memory, :description, :words, :photo, :photo_count, :files, :warning, :reflection_count, :comment_count)

    def initialize(page, viewer:)
      @page = page
      @viewer = viewer
    end

    def entries
      @entries ||= @page.map { |memory| entry_for(memory) }
    end

    def empty? = entries.empty?

    # The newest with a picture to show, which a community's page puts first.
    def lead = entries.find { |entry| entry.photo && !entry.warning }

    private

    def entry_for(memory)
      own = author_parts.fetch(memory.id, [])
      photos = own.select(&:ready_to_serve?).sort_by(&:place_in_order)
      files = own.select(&:kind_file?)
      shown = [ own.find(&:kind_written_reflection?), photos.first ]
      Entry.new(memory: memory, description: descriptions[memory.id], words: (shown.first if shown.first&.quotable?), photo: shown.last, photo_count: photos.size,
        files: files, warning: [ *shown, *files ].compact.filter_map(&:content_warning).first,
        reflection_count: reflection_counts.fetch(memory.id, 0), comment_count: comment_counts.fetch(memory.id, 0))
    end

    def ids = @page.map(&:id)

    def descriptions = @descriptions ||= Memory.describe_for(@viewer, @page.to_a)

    def author_parts
      @author_parts ||= begin
        found = MemoryResource.visible_to(@viewer).where(memory_id: ids).order(:id).to_a
          .select { |resource| resource.contributor_id == author_of(resource.memory_id) }
        photos = found.select(&:kind_photo?)
        ActiveRecord::Associations::Preloader.new(records: photos, associations: Photo::ON_A_MEMORY).call if photos.any?
        written = found - photos
        ActiveRecord::Associations::Preloader.new(records: written, associations: :rich_text_words).call if written.any?
        found.group_by(&:memory_id)
      end
    end

    def author_of(memory_id) = (@authors ||= @page.to_h { |memory| [ memory.id, memory.author_id ] }).fetch(memory_id)

    def reflection_counts
      @reflection_counts ||= MemoryResource.reflections_for(@viewer).where(memory_id: ids).group(:memory_id).count
    end

    def comment_counts
      @comment_counts ||= Comment.visible_to(@viewer).where(memory_id: ids).group(:memory_id).count
    end
  end
end
