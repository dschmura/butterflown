# One memory following another in the same community, by memory ids only; each end is read through visible_to.
# A link its upstream author removed stays, refusing that pair again. See /docs/developer/memories.
class MemoryLink < ApplicationRecord
  include Tenanted

  class NotTheirs < StandardError; end

  belongs_to :downstream, class_name: "Memory"
  belongs_to :upstream, class_name: "Memory"

  scope :active, -> { where(removed_at: nil) }

  before_validation { self.workspace ||= downstream&.workspace }

  # The upstream author takes the link off their memory; the downstream stays as it is.
  def remove!(by:)
    transaction do
      lock!
      raise NotTheirs unless removed_at.nil? && by.present? && upstream.author_id == by.id

      update!(removed_at: Time.current)
    end
  end
end
