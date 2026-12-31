# Deleted records PurgeDeletedRecordsJob may destroy for good. Not for every Discardable: a removed member's row is what lets them back in.
# See /docs/developer/architecture (Deletion).
module Purgeable
  extend ActiveSupport::Concern

  included do
    scope :purgeable, ->(before) { discarded.where(discarded_at: ...before) }
  end

  # Whether it was destroyed.
  def purge!(before:) = while_purgeable(before, &:destroy!)

  # A locked workspace may be under review, so nothing in it goes.
  def purge_held? = raise(NotImplementedError, "#{self.class} must define purge_held?")

  private

  # Read again inside the transaction, so one brought back or locked since it was found stays.
  def while_purgeable(before)
    transaction do
      current = self.class.purgeable(before).lock.find_by(id:)
      next false if current.nil? || current.purge_held?

      yield current
      true
    end
  end
end
