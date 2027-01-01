# The form's "This follows from…" choices: memories the author sees here, the newest or those matching what they
# typed, named by their title, their words or a photo's description, keeping the chosen one while in sight. See /docs/developer/memories.
module LinkingHelper
  # The choices as [label, id] pairs, and how many of them the search found, not counting the one kept as chosen.
  FollowChoices = Data.define(:choices, :matched)

  def follow_choices(memory, workspace, query: nil)
    found = Memory.followable_by(memory.author, workspace: workspace, except: (memory if memory.persisted?))
    offered = if query.nil?
      found.limit(Memory::Linking::PICKER_LIMIT).includes(:author, workspace: :memberships).to_a
    else
      Memory::Search.new(query, viewer: memory.author, community: workspace).results.reject { |each| each.id == memory.id }.tap do |found|
        ActiveRecord::Associations::Preloader.new(records: found, associations: [ :author, { workspace: :memberships } ]).call if found.any?
      end
    end
    matched = offered.size
    chosen = memory.follows_memory_id
    offered += found.where(id: chosen).includes(:author, workspace: :memberships).to_a if chosen && offered.none? { |each| each.id == chosen }
    parts = own_parts_seen_by(memory.author, offered)
    descriptions = Memory.describe_for(memory.author, offered)
    FollowChoices.new(choices: offered.map { |each| [ follow_label(each, parts.fetch(each.id, []), title: descriptions[each.id]&.title), each.id ] }, matched: matched)
  end

  def follow_status(query, count)
    return t("workspaces.follow_choices.newest") if query.nil?
    return t("workspaces.follow_choices.too_short", count: Memory::Search::SHORTEST) if Memory::Search.plain(query).length < Memory::Search::SHORTEST

    count.zero? ? t("workspaces.follow_choices.none") : t("workspaces.follow_choices.found", count: count)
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

  # The title or the words first, so a list of them reads as what each memory says; a photo alone by its description.
  def follow_label(memory, parts, title: nil)
    words = title || parts.find(&:kind_written_reflection?)&.body.presence
    photo = parts.find(&:kind_photo?)
    key, text = words ? [ "choice", words ] : [ "photo_choice", (photo_alt(photo) if photo) ]
    t("workspaces.memories.form.follows.#{key}", credit: credit_label(memory.credit),
      date: l(viewer_day(memory.created_at), format: :long), words: text.to_s.truncate(70, separator: " "))
  end
end
