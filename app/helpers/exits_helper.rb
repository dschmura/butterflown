module ExitsHelper
  # A memory or reflection named by its opening words, or by its date when it has none, so each control says which.
  def exit_item_name(parts, created_at)
    words = parts.find(&:kind_written_reflection?)&.body.to_s.squish
    return t("exits.show.item_named", opening: words.truncate(48, separator: " ")) if words.present?

    t("exits.show.item_dated", date: l(created_at.to_date, format: :long))
  end

  # How they went, in the words the page opens with.
  def exit_departure_line(exit_page)
    t("exits.show.departure.#{exit_page.membership.departure}", date: l(exit_page.membership.discarded_at.to_date, format: :long))
  end
end
