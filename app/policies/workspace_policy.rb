class WorkspacePolicy < ApplicationPolicy
  def index?
    true
  end

  def create?
    true
  end

  def new?
    create?
  end

  def show?
    membership.present?
  end

  def update?
    can?("manage_workspace")
  end

  def archive?
    lifecycle_manageable?
  end

  def unarchive?
    lifecycle_manageable?
  end

  def destroy?
    lifecycle_manageable?
  end

  # A file for a memory's words: only someone who could put words there.
  def upload_into_words?
    return false unless membership && record.accepts_new_memories?

    membership.may_post_memories? || membership.may_reflect? || membership.may_comment?
  end

  def ask_for_longer_video?
    LongerVideos.enabled? && record.file_type_on?(:video) && upload_into_words?
  end

  private

  # archive?/unarchive?/destroy? share one predicate so the three can't
  # silently drift (same pattern as ApplicationPolicy's new? -> create?).
  def lifecycle_manageable?
    can?("manage_workspace") && !record.home?
  end
end
