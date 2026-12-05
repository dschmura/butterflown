module Workspaces
  # A community's people, and each person's page: the memories they shared and the ones that name them, as the
  # viewer can see them. Every memory read goes through Memory.visible_to. See /docs/developer/people.
  class PeopleController < ApplicationController
    include WorkspaceScoped

    def index
      authorize :person, :index?
      @people = @workspace.memberships.kept.includes(:user, :role).sort_by { |membership| [ membership.user.full_name.downcase, membership.id ] }
      @blocked_ids = viewers_blocks.pluck(:blocked_id).to_set
    end

    # Someone who has left, or isn't here, is not found, the same as an id that never was.
    def show
      authorize :person, :show?
      @person = @workspace.memberships.kept.includes(:user, :role).find(params[:id])
      found = Memory.featuring(@person.user, viewer: Current.user).where(workspace: @workspace)
        .includes(:author, workspace: :memberships).order(created_at: :desc, id: :desc)
      @pagy, page = pagy(found, limit: 20)
      @feed = Memory::Feed.new(page, viewer: Current.user)
      set_blocking unless @person.user_id == Current.user.id
    end

    private

    # The viewer's own blocks that hold here. Only theirs: nothing on any page says who blocked the viewer.
    def viewers_blocks = Block.where(blocker: Current.user).covering(@workspace)

    def set_blocking
      @blocks = viewers_blocks.where(blocked: @person.user).to_a
      @reported = @blocks.any? && BlockReport.open.exists?(workspace: @workspace, reporter: Current.user, reported: @person.user)
    end
  end
end
