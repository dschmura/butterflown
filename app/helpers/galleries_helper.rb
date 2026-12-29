# Words and addresses for a community's gallery. See /docs/developer/browsing.
module GalleriesHelper
  # Each filter in force, in words, with the gallery's address without it.
  def gallery_filters(workspace, tags:, person:)
    asked = { tag: tags.map(&:id), person: person&.id }
    by_tag = tags.map do |tag|
      [ t("workspaces.galleries.filters.tagged", tag: tag.name), workspace_gallery_path(workspace, **asked, tag: asked[:tag] - [ tag.id ]) ]
    end
    by_person = [ [ t("workspaces.galleries.filters.featuring", name: person.user.full_name), workspace_gallery_path(workspace, **asked, person: nil) ] ] if person
    [ *by_tag, *by_person ]
  end

  # A picture's description, or its caption, or words that say it has neither.
  def gallery_picture_alt(file) = file.alt || file.stored_file.description.presence || file.caption || t("workspaces.galleries.file.picture")

  # Whether anything was said of a photo or a file, so its link is told apart from another's.
  def gallery_item_described?(item)
    return item.alt_text.present? if item.respond_to?(:alt_text)

    [ item.alt, item.caption, item.stored_file.description ].any?(&:present?)
  end

  # What a file is, with a recording's length once it is known.
  def gallery_file_kind(stored_file)
    kind, length = stored_file.kind, stored_file.recording_length
    length ? t("workspaces.galleries.file.#{kind}_long", length: length) : t("workspaces.galleries.file.#{kind}")
  end

  # The people to choose from, after anyone at all.
  def gallery_people(people) = [ [ "", t("workspaces.galleries.filters.anyone") ], *people.map { |membership| [ membership.id, membership.user.full_name ] } ]
end
