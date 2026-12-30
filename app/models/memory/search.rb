class Memory
  # Words are encrypted, so a search reads the viewer's newest memories and matches as it goes; never by a name,
  # which could unmask an anonymous author. See /docs/developer/browsing.
  class Search
    READS = 1000
    SHOWN = 50
    SHORTEST = 2
    LONGEST = 200
    BATCH = 100
    SHOWN_FIRST = %i[words reflection photo tag].freeze

    attr_reader :query

    def initialize(query, viewer:, community:)
      @query = query.to_s.squish.first(LONGEST)
      @wanted = self.class.plain(@query)
      @viewer = viewer
      @community = community
    end

    def self.plain(text) = fold(text.to_s).squish

    # Without accents or case, and with a phone's curly apostrophe as the one on a keyboard.
    def self.fold(text) = text.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").tr("‘’", "'").downcase

    def searchable? = @wanted.length >= SHORTEST

    def results
      search
      @results
    end

    # Older memories may match too: it found more than it shows, or stopped reading before the oldest.
    def stopped_early?
      search
      @stopped_early
    end

    # What to show of a memory it found: its own words first, then others', a photo's, a tag. Nothing when only what
    # stands beside it matched, or when a content warning covers all that did.
    def line_for(memory)
      search
      @matching.fetch(memory.id, []).reject { |line| line.from == :description || behind_a_warning.include?(line.part_id) }
        .min_by { |line| SHOWN_FIRST.index(line.from) }
    end

    private

    def behind_a_warning
      @behind_a_warning ||= MemoryResource.visible_to(@viewer).joins(:memory)
        .where(memory_id: @results.map(&:id)).where(Gallery::BEHIND_A_WARNING).pluck(:id).to_set
    end

    def search
      return if defined?(@results)

      @matching = {}
      matched = searchable? ? read_batches : []
      @results = matched.first(SHOWN)
      @stopped_early = matched.size > SHOWN || (searchable? && candidates.offset(@read).exists?)
    end

    # One past a page, so a page that is exactly full isn't taken for one with more behind it.
    def read_batches
      @read = 0
      matched = []
      while @read < READS && matched.size <= SHOWN
        batch = candidates.offset(@read).limit([ BATCH, READS - @read ].min).to_a
        break if batch.empty?

        @read += batch.size
        lines = lines_for(batch)
        matched.concat(batch.select { |memory| (@matching[memory.id] = lines.fetch(memory.id, []).select { |line| line.matches?(@wanted) }).any? })
      end
      matched
    end

    def candidates
      Memory.visible_to(@viewer).hiding_authors_blocked_by(@viewer).where(workspace: @community).order(created_at: :desc, id: :desc)
    end

    # What each memory's page shows this viewer, less the parts it folds away as written by someone they blocked.
    def lines_for(batch)
      memories = batch.index_by(&:id)
      parts = MemoryResource.visible_to(@viewer).where(memory_id: memories.keys).to_a.reject { |part| folded?(part, memories.fetch(part.memory_id)) }
      written = parts.select(&:kind_written_reflection?)
      parts = with_their_words(parts, written, memories)
      ActiveRecord::Associations::Preloader.new(records: written, associations: :rich_text_words).call if written.any?
      lines = parts.group_by(&:memory_id).transform_values { |found| found.flat_map { |part| part_lines(part, memories.fetch(part.memory_id)) } }
      by_part = parts.to_h { |part| [ part.id, part.memory_id ] }
      Tagging.visible_to(@viewer).where(taggable_type: "Memory", taggable_id: memories.keys)
        .or(Tagging.visible_to(@viewer).where(taggable_type: "MemoryResource", taggable_id: by_part.keys)).includes(:tag)
        .each do |tagging|
          part_id = tagging.taggable_id unless tagging.taggable_type == "Memory"
          (lines[part_id ? by_part[part_id] : tagging.taggable_id] ||= []) << Line.new(from: :tag, text: tagging.tag.name, part_id: part_id)
        end
      Memory.describe_for(@viewer, batch).each do |id, description|
        (lines[id] ||= []).concat(description.to_h.values.compact.map { |text| Line.new(from: :description, text: text.to_s) })
      end
      lines
    end

    def part_lines(part, memory)
      from = part.kind_photo? ? :photo : part.contributor_id == memory.author_id ? :words : :reflection
      [ part.body, part.alt_text ].compact.map { |text| Line.new(from: from, text: text.to_s, part_id: part.id) }
    end

    # A reflection's photos are shown with its words, so once those are hidden they are too.
    def with_their_words(parts, written, memories)
      told = written.to_set { |words| [ words.memory_id, words.contributor_id ] }
      parts.select { |part| part.contributor_id == memories.fetch(part.memory_id).author_id || told.include?([ part.memory_id, part.contributor_id ]) }
    end

    # Never an anonymous author's own part, whose leaving out would say who wrote it.
    def folded?(part, memory)
      return false if memory.anonymous? && part.contributor_id == memory.author_id

      blocked_by_viewer.include?(part.contributor_id)
    end

    def blocked_by_viewer
      @blocked_by_viewer ||= Block.where(blocker_id: @viewer.id)
        .merge(Block.where(workspace_id: @community.id).or(Block.where(everywhere: true))).pluck(:blocked_id).to_set
    end
  end
end
