class Memory
  # One person's reflection as they write it: their words, and the photos and files they add to someone's memory, saved
  # or deleted together, and never anyone else's parts. ReflectionPolicy decides who may. /docs/developer/screens
  class Reflecting
    include ActiveModel::Model

    attr_reader :memory, :writer

    def initialize(memory:, writer:)
      @memory = memory
      @writer = writer
    end

    def self.model_name = ActiveModel::Name.new(self, nil, "Reflection")

    def persisted? = words.persisted?

    def to_key = persisted? ? [ words.id ] : nil

    # Their words: the reflection itself, and what policies, comments and keeping are about.
    def words = own_resources.find(&:kind_written_reflection?) || own_resources.unshift(new_part("written_reflection")).first

    def own_resources
      @own_resources ||= MemoryResource.where(memory: memory, contributor: writer).order(:id).includes(:rich_text_words).to_a
    end

    # For the form, which shows each saved photo. The tags are read at once, or Bullet calls them unused where the
    # writer may not tag.
    def own_parts
      photos = own_resources.select { |part| part.kind_photo? && part.persisted? }
      ActiveRecord::Associations::Preloader.new(records: photos, associations: Photo::ON_A_MEMORY).call if photos.any?
      tagged = own_resources.select { |part| part.persisted? && !part.kind_written_reflection? && part.tag_words_shown.nil? }
      ActiveRecord::Associations::Preloader.new(records: tagged, associations: { taggings: :tag }).call if tagged.any?
      tagged.each(&:tag_words)
      own_resources
    end

    # Moderation holds the memory, or hides a part of theirs: they can't change it now, though they may delete it.
    def held_by_moderation? = Flag.holding(memory).exists? || own_resources.any? { |part| part.persisted? && part.hidden_at? }

    def new_part(kind) = MemoryResource.new(memory: memory, contributor: writer, kind: kind)

    # As a form sends them back: ids name the writer's own parts, anything else is ignored; new slots left
    # untouched are dropped, and a part's kind is taken only when it is added.
    def own_resources_attributes=(attributes)
      attributes.to_h.each_value do |attrs|
        attrs = attrs.to_h.stringify_keys
        if attrs["id"].present?
          part = own_resources.find { |resource| resource.id.to_s == attrs["id"].to_s }
          next unless part

          ActiveModel::Type::Boolean.new.cast(attrs["_destroy"]) ? part.mark_for_destruction : part.assign_attributes(attrs.except("id", "_destroy", *Composing::CHOSEN_ONCE))
        elsif attrs["kind"] == "written_reflection"
          words.assign_attributes(attrs.slice("body", "words"))
        elsif attrs["kind"].in?(%w[photo file]) && !Composing::UNTOUCHED.call(attrs)
          own_resources << new_part(attrs["kind"]).tap { |part| part.assign_attributes(attrs.except("id", "_destroy", "kind")) }
        end
      end
    end

    def valid?(context = nil)
      errors.clear
      kept = own_resources.reject(&:marked_for_destruction?)
      # Every part's validation reads both photo attachments, so they are read once for all of them.
      saved = kept.select(&:persisted?)
      ActiveRecord::Associations::Preloader.new(records: saved, associations: %i[photo_attachment photo_original_attachment]).call if saved.any?
      checked = kept.map(&:valid?).all?
      added = own_resources.count { |part| part.new_record? && part.kind_photo? && !part.chosen_photo? }
      errors.add(:base, :too_many_photos, count: Composing::PHOTOS_AT_A_TIME) if added > Composing::PHOTOS_AT_A_TIME
      errors.add(:base, :photo_twice) if MemoryResource.photo_twice?(kept)
      checked && errors.empty?
    end

    def save
      return false unless valid?

      MemoryResource.transaction do
        let_go(own_resources.select(&:marked_for_destruction?))
        kept = own_resources.reject(&:marked_for_destruction?)
        # Looked up again, since one could have been deleted while the others were cleaned.
        kept.select(&:chosen_photo?).each { |part| part.association(:owned_photo).reset }
        kept.each(&:save!)
        MemoryResource.name_new_parts!(kept)
      end
      @own_resources = nil
      true
    rescue ActiveRecord::RecordInvalid
      false
    end

    # Everything of theirs on the memory, with the comments under their words.
    def destroy!
      MemoryResource.transaction { let_go(own_resources.select(&:persisted?)) }
      @own_resources = nil
    end

    private

    # One at a time, each read on its own, so what goes with one doesn't load every part's.
    def let_go(parts) = parts.each { |part| MemoryResource.find(part.id).destroy! }
  end
end
