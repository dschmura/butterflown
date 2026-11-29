# My Butterflown: the signed-in home outside any community, with the person's own drafts and memories in
# every community they belong to, read through Memory.visible_to. See /docs/developer/screens.
class HomesController < ApplicationController
  def show
    mine = Memory.visible_to(Current.user).where(author: Current.user)
      .includes(:workspace).order(created_at: :desc, id: :desc).to_a
    entries = Memory::Feed.new(mine, viewer: Current.user).entries
    @drafts, @shared = entries.partition { |entry| entry.memory.visibility == "only_me" }
      .map { |group| group.group_by { |entry| entry.memory.workspace } }
  end
end
