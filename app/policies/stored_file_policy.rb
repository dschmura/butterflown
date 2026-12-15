# A stored file's holder decides; this only asks it. See /docs/developer/stored-files.
class StoredFilePolicy < ApplicationPolicy
  def show? = record.visible_to?(user)

  def original? = record.original_for?(user)
end
