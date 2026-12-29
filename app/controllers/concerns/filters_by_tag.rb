# The tags a page's address asks for (`?tag=ID`, or `tag[]=` for several). See /docs/developer/browsing.
module FiltersByTag
  extend ActiveSupport::Concern

  private

  # Only words the viewer knows here. One they don't, or too many at once, is not found, the same as one that
  # never was, so a filter never says a word exists or what it is.
  def tags_asked_for
    ids = [ *params[:tag] ].grep(String).compact_blank.uniq
    return [] if ids.empty?

    found = (Tag.known_to(Current.user, community: @workspace).where(id: ids).to_a if ids.size <= Tagging::PER_ITEM)
    raise ActiveRecord::RecordNotFound unless found&.size == ids.size

    found.sort_by(&:normalized_name)
  end
end
