class Memory
  # Words are encrypted, so a search reads the viewer's newest memories and matches as it goes; never by a name,
  # which could unmask an anonymous author. See /docs/developer/browsing.
  class Search
    READS = 1000
    SHOWN = 50
    SHORTEST = 2
    BATCH = 100

    attr_reader :query

    def initialize(query, viewer:, community:)
      @query = query.to_s.squish
      @wanted = self.class.plain(@query)
      @viewer = viewer
      @community = community
    end

    def self.plain(text) = text.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.squish

    def searchable? = @wanted.length >= SHORTEST

    def results
      search
      @results
    end

    def stopped_early?
      search
      @stopped_early
    end

    private

    def search
      return if defined?(@results)

      @results = []
      @read = 0
      read_batches if searchable?
      @stopped_early = @results.size >= SHOWN || (@read >= READS && candidates.offset(READS).exists?)
    end

    def read_batches
      while @read < READS && @results.size < SHOWN
        batch = candidates.offset(@read).limit([ BATCH, READS - @read ].min).to_a
        break if batch.empty?

        @read += batch.size
        texts = texts_for(batch.map(&:id))
        @results.concat(batch.select { |memory| texts.fetch(memory.id, []).any? { |text| self.class.plain(text).include?(@wanted) } })
      end
      @results = @results.first(SHOWN)
    end

    def candidates
      Memory.visible_to(@viewer).hiding_authors_blocked_by(@viewer).where(workspace: @community).order(created_at: :desc, id: :desc)
    end

    def texts_for(ids)
      parts = MemoryResource.visible_to(@viewer).where(memory_id: ids).to_a
      written = parts.select(&:kind_written_reflection?)
      ActiveRecord::Associations::Preloader.new(records: written, associations: :rich_text_words).call if written.any?
      texts = parts.group_by(&:memory_id).transform_values { |found| found.flat_map { |part| [ part.body, part.alt_text ] }.compact }
      by_part = parts.to_h { |part| [ part.id, part.memory_id ] }
      Tagging.visible_to(@viewer).where(taggable_type: "Memory", taggable_id: ids)
        .or(Tagging.visible_to(@viewer).where(taggable_type: "MemoryResource", taggable_id: by_part.keys)).includes(:tag)
        .each { |tagging| (texts[tagging.taggable_type == "Memory" ? tagging.taggable_id : by_part[tagging.taggable_id]] ||= []) << tagging.tag.name }
      texts
    end
  end
end
