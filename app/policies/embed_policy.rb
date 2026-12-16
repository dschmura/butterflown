# An embed's holder decides; this only asks it. See /docs/developer/embeds.
class EmbedPolicy < ApplicationPolicy
  def show? = record.visible_to?(user)
end
