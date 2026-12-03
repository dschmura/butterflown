# A person's own mention setting in each of their communities; the controller only ever loads their own.
class Settings::MentionSettingsPolicy < ApplicationPolicy
  def edit?
    user.present?
  end

  def update?
    user.present?
  end
end
