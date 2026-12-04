# Asking to delete your own account, and only yours; once asked, the 30 days run and asking again changes nothing.
class Settings::AccountDeletionPolicy < ApplicationPolicy
  def new? = create?

  def create? = user.present? && record == user && !user.deletion_pending? && !user.deleted?

  # Answering the question signing in asks during the 30 days: cancel it, or keep it going.
  def answer? = user.present? && record == user && user.deletion_pending?
end
