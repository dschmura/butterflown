# A stored file's holder decides; this only asks it. See /docs/developer/stored-files.
class StoredFilePolicy < ApplicationPolicy
  def show? = record.visible_to?(user)

  def original? = record.original_for?(user)

  # A re-homed file's uploader never sent it here, so the holder must also show it to them, as for its original.
  def preview? = record.uploaded? && record.uploader_id == user&.id && (!record.rehomed? || record.visible_to?(user))

  def upload? = preview?

  def update? = record.owner == user && record.visible_to?(user)
end
