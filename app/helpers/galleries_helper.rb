# Words and addresses for a community's gallery. See /docs/developer/browsing.
module GalleriesHelper
  # Each filter in force, in words, with the gallery's address without it.
  def gallery_filters(workspace, tags:, person:, years:)
    asked = { tag: tags.map(&:id), person: person&.id, from: years&.begin, to: years&.end }
    by_tag = tags.map do |tag|
      [ t("workspaces.galleries.filters.tagged", tag: tag.name), workspace_gallery_path(workspace, **asked, tag: asked[:tag] - [ tag.id ]) ]
    end
    by_person = [ [ t("workspaces.galleries.filters.featuring", name: person.user.full_name), workspace_gallery_path(workspace, **asked, person: nil) ] ] if person
    by_year = [ [ gallery_years(years), workspace_gallery_path(workspace, **asked, from: nil, to: nil) ] ] if years
    [ *by_tag, *by_person, *by_year ]
  end

  def gallery_years(years)
    from, to = years.begin, years.end
    return t("workspaces.galleries.filters.in_year", year: from) if from == to
    return t("workspaces.galleries.filters.since", year: from) if to.nil?
    return t("workspaces.galleries.filters.until", year: to) if from.nil?

    t("workspaces.galleries.filters.between", from: from, to: to)
  end

  # How a memory with so many pictures lies in the gallery's three columns, and its pictures in it. One or two are larger.
  def gallery_layout(shown)
    case shown.size
    when 1 then { columns: 1, class: "", grid: "grid-cols-1", tile: "aspect-[3/2]" }
    when 2 then { columns: 2, class: "sm:col-span-2", grid: "grid-cols-2", tile: "aspect-square sm:aspect-[3/2]" }
    else { columns: 3, class: "sm:col-span-full", grid: "grid-cols-2 sm:grid-cols-3 lg:grid-cols-6", tile: "aspect-square" }
    end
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

  def gallery_file_icon(stored_file) = { "video" => :play, "audio" => :musical_note }.fetch(stored_file.kind, :document_text)

  # The people to choose from, after anyone at all.
  def gallery_people(people) = [ [ "", t("workspaces.galleries.filters.anyone") ], *people.map { |membership| [ membership.id, membership.user.full_name ] } ]
end
