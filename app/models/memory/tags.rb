class Memory
  # A memory's Tags page: the memory and the reflection it was opened from, their tags, and the words on offer.
  # Every read goes through visible_to; TaggingPolicy decides who adds or takes off. See /docs/developer/tags.
  class Tags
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

    # The community's words already on something this viewer can see, by name. A word only on what they can't see
    # stays unknown to them: a word typed that matches it joins it without a sign.
    def choices
      @choices ||= Tag.where(workspace_id: memory.workspace_id, id: Tagging.visible_to(viewer).select(:tag_id)).order(:normalized_name).to_a
    end

    private

    def taggings
      @taggings ||= Tagging.visible_to(viewer).where(taggable: targets).includes(:tag).to_a
        .sort_by { |tagging| tagging.tag.normalized_name }.group_by { |tagging| [ tagging.taggable_type, tagging.taggable_id ] }
    end
  end
end
