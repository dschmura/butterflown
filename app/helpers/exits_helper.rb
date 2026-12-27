module ExitsHelper
  # Each memory and reflection on an exit page named by its title or opening words, or its date when it has none, and numbered
  # when two would read the same, so every control says which one it acts on.
  def exit_item_names(page)
    items = page.memories.map { |memory| [ [ :memory, memory.id ], page.parts_on(memory.id), memory.created_at, memory.title ] } +
      page.reflections.map { |reflection| [ [ :reflection, reflection.id ], page.parts_on(reflection.memory_id), reflection.created_at ] }
    names = items.to_h { |key, parts, created_at, title| [ key, exit_item_name(parts, created_at, title: title) ] }
    names.values.tally.select { |_name, count| count > 1 }.each_key do |shared|
      names.select { |_key, name| name == shared }.keys.each.with_index(1) do |key, number|
        names[key] = t("exits.show.item_numbered", name: shared, number: number)
      end
    end
    names
  end

  # How they went, in the words the page opens with.
  def exit_departure_line(exit_page)
    t("exits.show.departure.#{exit_page.membership.departure}", date: l(exit_page.membership.discarded_at.to_date, format: :long))
  end

  private

  def exit_item_name(parts, created_at, title: nil)
    written = parts.find(&:kind_written_reflection?)
    opening = title&.truncate(48, separator: " ") || (words_excerpt(written, length: 48) if written)
    return t("exits.show.item_named", opening: opening) if opening.present?

    t("exits.show.item_dated", date: l(viewer_day(created_at), format: :long))
  end
end
