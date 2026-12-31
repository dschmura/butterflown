# Your memories: the signed-in home outside any community, with the person's own drafts and memories in
# every community they belong to, read through Memory.visible_to. See /docs/developer/screens.
class HomesController < ApplicationController
  include KeepsCommunityInReach

  before_action :keep_community_in_reach

  def show
    mine = Memory.visible_to(Current.user).where(author: Current.user)
      .includes(:author, workspace: :memberships).in_order_of(:visibility, %w[only_me], filter: false).order(created_at: :desc, id: :desc)
    @totals = { drafts: mine.where(visibility: "only_me").count, shared: mine.where.not(visibility: "only_me").count }
    @pagy, page = pagy(mine, limit: 20)
    entries = Memory::Feed.new(page, viewer: Current.user).entries
    @drafts, @shared = entries.partition { |entry| entry.memory.visibility == "only_me" }
    @several_communities = Current.user.workspaces.kept.where(personal: false).many?
    @taking_part = MyButterflown.new(Current.user)
    @exit_pages = ExitPage.all_for(Current.user)
  end
end
