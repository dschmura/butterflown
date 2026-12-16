class EmbedPolicy < ApplicationPolicy
  def show? = record.visible_to?(user)
end
