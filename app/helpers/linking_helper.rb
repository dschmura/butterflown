# The form's "This follows from…" choices: memories the author sees in this community, named as the feed names
# them, with the one already chosen kept when it is still in their sight. See /docs/developer/memories.
module LinkingHelper
  def follow_choices(memory, workspace)
    found = Memory.followable_by(memory.author, workspace: workspace, except: (memory if memory.persisted?))
    recent = found.limit(Memory::Linking::PICKER_LIMIT).includes(:author, workspace: :memberships).to_a
    chosen = memory.follows_memory_id
    recent += found.where(id: chosen).includes(:author, workspace: :memberships).to_a if chosen && recent.none? { |each| each.id == chosen }
    Memory::Feed.new(recent, viewer: memory.author).entries.map { |entry| [ follow_label(entry), entry.memory.id ] }
  end

  private

  def follow_label(entry)
    words = entry.words&.body || entry.photo&.alt_text
    t("workspaces.memories.form.follows.choice", credit: credit_label(entry.memory.credit),
      date: l(entry.memory.created_at.to_date, format: :long), words: truncate(words.to_s, length: 70, separator: " "))
  end
end
