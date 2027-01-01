class Memory
  # A memory's Tags page: the memory and the reflection or photo it was opened from, their tags, and the words on offer.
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

    def targets = @targets ||= [ memory, part ].compact

    # The reflection, photo or file on this memory the page was opened from, when the viewer can see it. The author's own
    # words are the memory's, tagged as the memory.
    def part
      return @part if defined?(@part)

      found = (MemoryResource.visible_to(viewer).where(memory_id: memory.id).find_by(id: @part_id) if @part_id.present?)
      @part = found if found && (found.reflection? || found.kind_photo? || found.kind_file?)
    end

    # The author's photos, to show what a tag on the memory covers. None once the page is about one part.
    def photos = part || reading.folded?(memory) ? [] : reading.author_parts.select { |found| in_the_open?(found) }

    # Whether a target's picture may stand on the page unasked: never one behind a warning or a block's fold.
    def pictured?(target)
      target != memory && in_the_open?(target) && !reading.folded?(target) && !reading.folded?(memory)
    end

    # The target a form names: "memory", or the reflection's id.
    def target_named(key) = targets.find { |target| key_for(target) == key.to_s }

    def key_for(target) = target.is_a?(Memory) ? "memory" : target.id.to_s

    def on(target) = taggings.fetch([ target.class.name, target.id ], [])

    # The community's words the viewer knows, most used first. One typed that matches a word they don't know joins
    # it without a sign.
    def choices = @choices ||= Tag.most_used_by(viewer, community: memory.workspace, limit: CHOICES_LIMIT)

    private

    def in_the_open?(found) = found.ready_to_serve? && found.content_warning.blank?

    def reading = @reading ||= Reading.new(memory, viewer: viewer)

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
