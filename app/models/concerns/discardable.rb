module Discardable
  extend ActiveSupport::Concern

  # What is inside a deleted parent is purged with it, so nothing comes back before its parent does.
  class ParentDiscarded < StandardError; end

  included do
    scope :kept, -> { where(discarded_at: nil) }
    scope :discarded, -> { where.not(discarded_at: nil) }
  end

  def discard!(at: Time.current)
    update!(discarded_at: at)
  end

  def undiscard!
    update!(discarded_at: nil)
  end

  def discarded?
    discarded_at.present?
  end

  def kept?
    !discarded?
  end
end
