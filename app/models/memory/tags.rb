class Memory
  # A memory's Tags page: the memory and the reflection it was opened from, their tags, and the words on offer.
  # Every read goes through visible_to; TaggingPolicy decides who adds or takes off. See /docs/developer/tags.
  class Tags
    # Words the form lists at most; any other is still a word to type.
    CHOICES_LIMIT = 200

    attr_reader :memory, :viewer

    def initialize(memory, viewer:, part_id: nil)
      @memory = memory
      @viewer = viewer
      @part_id = part_id
    end

    def targets = @targets ||= [ memory, reflection ].compact

    # The reflection on this memory the page was opened from, when the viewer can see it.
    def reflection
      return @reflection if defined?(@reflection)

      found = (MemoryResource.visible_to(viewer).where(memory_id: memory.id).find_by(id: @part_id) if @part_id.present?)
      @reflection = found if found&.reflection?
    end

    # The target a form names: "memory", or the reflection's id.
    def target_named(key) = targets.find { |target| key_for(target) == key.to_s }

    def key_for(target) = target.is_a?(Memory) ? "memory" : target.id.to_s

    def on(target) = taggings.fetch([ target.class.name, target.id ], [])

    # The community's words on what this viewer can see, less memories by people they blocked, most used first. A
    # word only on what they can't see stays unknown to them: one typed that matches it joins it without a sign.
    def choices
      @choices ||= begin
        shown = Memory.visible_to(viewer).hiding_authors_blocked_by(viewer).where(workspace_id: memory.workspace_id).select(:id)
        on_shown = Tagging.where(taggable_type: "Memory", taggable_id: shown)
          .or(Tagging.where(taggable_type: "MemoryResource", taggable_id: MemoryResource.where(memory_id: shown).select(:id)))
        used = Tagging.visible_to(viewer).merge(on_shown).joins(:tag).where(tags: { workspace_id: memory.workspace_id })
          .group(:tag_id, "tags.normalized_name").order(Arel.sql("COUNT(*) DESC"), "tags.normalized_name")
          .limit(CHOICES_LIMIT).count.keys.map(&:first)
        Tag.where(id: used).index_by(&:id).values_at(*used)
      end
    end

    private

    # Each handed the target already in hand, so asking a policy about a row reads nothing more.
    def taggings
      @taggings ||= begin
        by_key = targets.index_by { |target| [ target.class.name, target.id ] }
        Tagging.visible_to(viewer).where(taggable: targets).includes(:tag).to_a
          .each { |tagging| tagging.association(:taggable).inversed_from(by_key.fetch([ tagging.taggable_type, tagging.taggable_id ])) }
          .sort_by { |tagging| tagging.tag.normalized_name }.group_by { |tagging| [ tagging.taggable_type, tagging.taggable_id ] }
      end
    end
  end
end
