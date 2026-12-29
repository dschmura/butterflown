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

  # The people to choose from, after anyone at all.
  def gallery_people(people) = [ [ "", t("workspaces.galleries.filters.anyone") ], *people.map { |membership| [ membership.id, membership.user.full_name ] } ]
end
