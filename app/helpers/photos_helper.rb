# Words for Your photos. See /docs/developer/memories.
module PhotosHelper
  # Nothing to choose from until they have added one.
  def photos_to_choose_from?
    return @photos_to_choose_from if defined?(@photos_to_choose_from)

    @photos_to_choose_from = Current.user.photos.exists?
  end

  # What it shows, or enough to know it from the others until someone says.
  def own_photo_name(photo)
    photo.description.presence || t("photos.index.undescribed", file: photo.image.filename, date: photo_added_on(photo))
  end

  def photo_shared_id(form) = form.field_id(:photo_id, "shared")

  # A memory's title, or the day it was shared when it has none its viewer may read.
  def photo_memory_name(memory, places)
    places.title_of(memory) || t("photos.index.untitled", date: l(viewer_day(memory.created_at), format: :long))
  end

  # The room there is for photos in no memory, and how much is taken once some is.
  def photo_allowance_line(allowance)
    total = number_to_human_size(allowance.total)
    used = allowance.used
    return t("photos.index.allowance", total: total) if used.zero?

    t("photos.index.allowance_used", used: number_to_human_size(used, precision: 2), total: total)
  end

  # What a delete takes, and every memory it comes off; one they can't open now is said, never named.
  def photo_delete_message(photo, places)
    named = photo.description.present? ? t("photos.delete.named", photo: photo.description.truncate(80)) : t("photos.delete.unnamed", file: photo.image.filename, date: photo_added_on(photo))
    used_in = places.of(photo).map { |memory| t("photos.delete.place", memory: photo_memory_name(memory, places), community: memory.workspace.name) }
    used_in << t("photos.delete.out_of_sight") if places.out_of_sight?(photo)
    return t("photos.delete.message", photo: named) if used_in.empty?

    t("photos.delete.message_in_use", photo: named, places: used_in.to_sentence)
  end

  private

  def photo_added_on(photo) = l(viewer_day(photo.created_at), format: :long)
end
