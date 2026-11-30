# The form's "This follows from…" choices: memories the author sees here, named by their words or a photo's
# description, keeping the chosen one while in sight. See /docs/developer/memories.
module LinkingHelper
  def follow_choices(memory, workspace)
    found = Memory.followable_by(memory.author, workspace: workspace, except: (memory if memory.persisted?))
    recent = found.limit(Memory::Linking::PICKER_LIMIT).includes(:author, workspace: :memberships).to_a
    chosen = memory.follows_memory_id
    recent += found.where(id: chosen).includes(:author, workspace: :memberships).to_a if chosen && recent.none? { |each| each.id == chosen }
    parts = own_parts_seen_by(memory.author, recent)
    recent.map { |each| [ follow_label(each, parts.fetch(each.id, [])), each.id ] }
  end

  private

  # Each memory's own parts the author sees, read together; no photo files, since only words are shown.
  def own_parts_seen_by(viewer, memories)
    authors = memories.to_h { |each| [ each.id, each.author_id ] }
    MemoryResource.visible_to(viewer).where(memory_id: authors.keys).order(:id).to_a
      .select { |part| part.contributor_id == authors[part.memory_id] }
      .tap { |parts| ActiveRecord::Associations::Preloader.new(records: parts.select(&:kind_written_reflection?), associations: :rich_text_words).call }
      .group_by(&:memory_id)
  end

  # The words first, so a list of them reads as what each memory says; a photo alone by its description.
  def follow_label(memory, parts)
    words = parts.find(&:kind_written_reflection?)&.body
    key, text = words ? [ "choice", words ] : [ "photo_choice", parts.find(&:kind_photo?)&.alt_text ]
    t("workspaces.memories.form.follows.#{key}", credit: credit_label(memory.credit),
      date: l(memory.created_at.to_date, format: :long), words: text.to_s.truncate(70, separator: " "))
  end
end
